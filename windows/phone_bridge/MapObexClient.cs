using System.Buffers.Binary;
using System.Globalization;
using System.Text;
using System.Xml.Linq;
using Windows.Devices.Bluetooth.Rfcomm;
using Windows.Networking.Sockets;
using Windows.Storage.Streams;

namespace PyramidMessages.PhoneBridge;

public sealed class MapObexClient : IAsyncDisposable
{
    private const byte ObexConnect = 0x80;
    private const byte ObexDisconnect = 0x81;
    private const byte ObexPut = 0x02;
    private const byte ObexGet = 0x03;
    private const byte ObexPutFinal = 0x82;
    private const byte ObexGetFinal = 0x83;
    private const byte ObexSetPath = 0x85;
    private const byte ResponseContinue = 0x90;
    private const byte ResponseSuccess = 0xA0;
    private const int MaximumPacketLength = 4096;
    private static readonly byte[] MapTarget =
    [
        0xBB, 0x58, 0x2B, 0x40, 0x42, 0x0C, 0x11, 0xDB,
        0xB0, 0xDE, 0x08, 0x00, 0x20, 0x0C, 0x9A, 0x66
    ];

    private RfcommDeviceService? service;
    private StreamSocket? socket;
    private Stream? input;
    private Stream? output;
    private uint? connectionId;
    private bool disposed;

    public bool IsConnected => socket is not null && input is not null && output is not null;

    public async Task ConnectAsync(RfcommDeviceService target, CancellationToken cancellationToken)
    {
        ThrowIfDisposed();

        service = target;
        socket = new StreamSocket();
        try
        {
            await socket.ConnectAsync(
                target.ConnectionHostName,
                target.ConnectionServiceName,
                SocketProtectionLevel.BluetoothEncryptionWithAuthentication).AsTask(cancellationToken);

            input = socket.InputStream.AsStreamForRead();
            output = socket.OutputStream.AsStreamForWrite();
            var connectPacket = new List<byte>
            {
                ObexConnect, 0, 0, 0x10, 0x00,
                (byte)(MaximumPacketLength >> 8),
                (byte)(MaximumPacketLength & 0xFF)
            };
            connectPacket.AddRange(ObexBytes.DataHeader(0x46, MapTarget));
            SetPacketLength(connectPacket);

            var response = await ExchangeRawAsync(connectPacket.ToArray(), cancellationToken, connectResponse: true);
            EnsureSuccess(response.Code, "La connexion au service MAP a été refusée.");
            connectionId = response.Headers.TryGetValue(0xCB, out var rawId) && rawId.Length == 4
                ? BinaryPrimitives.ReadUInt32BigEndian(rawId)
                : null;
        }
        catch
        {
            await CloseSocketAsync();
            throw;
        }
    }

    public async Task<IReadOnlyList<MapMessageRecord>> ReadMessagesAsync(int perFolderLimit, CancellationToken cancellationToken)
    {
        EnsureConnected();
        var folders = new[] { "inbox", "sent", "outbox", "draft", "deleted" };
        var results = new List<MapMessageRecord>();

        foreach (var folder in folders)
        {
            cancellationToken.ThrowIfCancellationRequested();
            byte[] listing;
            try
            {
                await NavigateToFolderAsync(folder, cancellationToken);
                listing = await GetObjectAsync(
                    new byte[][]
                    {
                        ObexBytes.Name(string.Empty),
                        ObexBytes.Type("x-bt/MAP-msg-listing"),
                        ObexBytes.ApplicationParameters(
                            new byte[]
                            {
                                0x01, 0x02, (byte)(perFolderLimit >> 8), (byte)perFolderLimit,
                                0x02, 0x02, 0x00, 0x00,
                                0x03, 0x01, 0xFF
                            })
                    },
                    cancellationToken);
            }
            catch (OperationCanceledException)
            {
                throw;
            }
            catch
            {
                continue;
            }

            if (listing.Length == 0)
            {
                continue;
            }

            foreach (var item in ParseListing(listing))
            {
                cancellationToken.ThrowIfCancellationRequested();
                try
                {
                    var body = await GetMessageBodyAsync(item.Handle, cancellationToken);
                    var outgoing = folder is "sent" or "outbox" or "draft";
                    var address = outgoing ? item.RecipientAddress : item.SenderAddress;
                    if (string.IsNullOrWhiteSpace(address))
                    {
                        address = outgoing ? item.SenderAddress : item.RecipientAddress;
                    }
                    if (string.IsNullOrWhiteSpace(address))
                    {
                        continue;
                    }

                    results.Add(new MapMessageRecord(
                        item.Handle,
                        folder,
                        address.Trim(),
                        item.Subject,
                        body,
                        item.Timestamp,
                        outgoing,
                        item.Read,
                        item.SenderName,
                        item.MessageType));
                }
                catch (OperationCanceledException)
                {
                    throw;
                }
                catch
                {
                    continue;
                }
            }
        }

        try
        {
            await NavigateToMessagesRootAsync(cancellationToken);
        }
        catch
        {
        }
        return results;
    }

    public async Task SendMessageAsync(string recipient, string body, CancellationToken cancellationToken)
    {
        EnsureConnected();
        if (string.IsNullOrWhiteSpace(recipient) || string.IsNullOrWhiteSpace(body))
        {
            throw new InvalidOperationException("Le numéro et le contenu du message sont obligatoires.");
        }

        var bMessage = CreateBMessage(recipient.Trim(), body);
        var firstHeaders = new List<byte[]>();
        if (connectionId.HasValue)
        {
            firstHeaders.Add(ConnectionHeader());
        }
        firstHeaders.Add(ObexBytes.Name("outbox"));
        firstHeaders.Add(ObexBytes.Type("x-bt/message"));
        firstHeaders.Add(ObexBytes.Length((uint)bMessage.Length));
        firstHeaders.Add(ObexBytes.ApplicationParameters([0x14, 0x01, 0x01, 0x0B, 0x01, 0x00, 0x0C, 0x01, 0x01]));

        var response = await ExchangeAsync(ObexPut, firstHeaders, cancellationToken);
        if (response.Code != ResponseContinue && response.Code != ResponseSuccess)
        {
            ThrowObexError(response.Code, "Le téléphone a refusé la préparation du message.");
        }

        if (response.Code == ResponseSuccess)
        {
            return;
        }

        var offset = 0;
        while (offset < bMessage.Length)
        {
            cancellationToken.ThrowIfCancellationRequested();
            var count = Math.Min(1800, bMessage.Length - offset);
            var chunk = bMessage.AsSpan(offset, count).ToArray();
            offset += count;
            var final = offset >= bMessage.Length;
            var headers = new List<byte[]>();
            if (connectionId.HasValue)
            {
                headers.Add(ConnectionHeader());
            }
            headers.Add(ObexBytes.DataHeader(final ? (byte)0x49 : (byte)0x48, chunk));

            response = await ExchangeAsync(final ? ObexPutFinal : ObexPut, headers, cancellationToken);
            if (!final && response.Code != ResponseContinue)
            {
                ThrowObexError(response.Code, "Le téléphone a interrompu le transfert du message.");
            }
        }

        if (response.Code != ResponseSuccess)
        {
            ThrowObexError(response.Code, "Le téléphone n’a pas confirmé l’envoi du message.");
        }
    }

    private async Task<string> GetMessageBodyAsync(string handle, CancellationToken cancellationToken)
    {
        var payload = await GetObjectAsync(
            new byte[][]
            {
                ObexBytes.Name(handle),
                ObexBytes.Type("x-bt/message"),
                ObexBytes.ApplicationParameters(new byte[] { 0x0A, 0x01, 0x01, 0x14, 0x01, 0x01 })
            },
            cancellationToken);

        var text = Encoding.UTF8.GetString(payload);
        var startTag = "BEGIN:MSG";
        var endTag = "END:MSG";
        var start = text.IndexOf(startTag, StringComparison.OrdinalIgnoreCase);
        if (start < 0)
        {
            return text.Trim();
        }

        start += startTag.Length;
        var end = text.IndexOf(endTag, start, StringComparison.OrdinalIgnoreCase);
        if (end < 0)
        {
            end = text.Length;
        }

        return text[start..end].Trim('\r', '\n', ' ', '\0');
    }

    private async Task<byte[]> GetObjectAsync(IReadOnlyList<byte[]> headers, CancellationToken cancellationToken)
    {
        var allHeaders = new List<byte[]>(headers);
        if (connectionId.HasValue)
        {
            allHeaders.Insert(0, ConnectionHeader());
        }

        var response = await ExchangeAsync(ObexGet, allHeaders, cancellationToken);
        using var content = new MemoryStream();
        while (true)
        {
            if (response.Headers.TryGetValue(0x48, out var body))
            {
                content.Write(body);
            }
            if (response.Headers.TryGetValue(0x49, out var endBody))
            {
                content.Write(endBody);
            }

            if (response.Code == ResponseSuccess)
            {
                return content.ToArray();
            }
            if (response.Code != ResponseContinue)
            {
                ThrowObexError(response.Code, "La lecture des messages a échoué.");
            }

            var continuationHeaders = connectionId.HasValue
                ? new[] { ConnectionHeader() }
                : Array.Empty<byte[]>();
            response = await ExchangeAsync(ObexGetFinal, continuationHeaders, cancellationToken);
        }
    }

    private async Task NavigateToFolderAsync(string folder, CancellationToken cancellationToken)
    {
        await NavigateToMessagesRootAsync(cancellationToken);
        await SetPathAsync(folder, 0x02, cancellationToken);
    }

    private async Task NavigateToMessagesRootAsync(CancellationToken cancellationToken)
    {
        for (var level = 0; level < 6; level++)
        {
            try
            {
                await SetPathAsync(string.Empty, 0x03, cancellationToken);
            }
            catch
            {
                break;
            }
        }

        await SetPathAsync("telecom", 0x02, cancellationToken);
        await SetPathAsync("msg", 0x02, cancellationToken);
    }

    private async Task SetPathAsync(string name, byte flags, CancellationToken cancellationToken)
    {
        var packet = new List<byte> { ObexSetPath, 0, 0, flags, 0 };
        if (connectionId.HasValue)
        {
            packet.AddRange(ConnectionHeader());
        }
        if ((flags & 0x01) == 0)
        {
            packet.AddRange(ObexBytes.Name(name));
        }
        SetPacketLength(packet);

        var response = await ExchangeRawAsync(packet.ToArray(), cancellationToken);
        EnsureSuccess(response.Code, "Le téléphone n’a pas accepté le changement de dossier MAP.");
    }

    private async Task<ObexResponse> ExchangeAsync(
        byte opcode,
        IReadOnlyList<byte[]> headers,
        CancellationToken cancellationToken)
    {
        var packet = new List<byte> { opcode, 0, 0 };
        foreach (var header in headers)
        {
            packet.AddRange(header);
        }
        SetPacketLength(packet);
        return await ExchangeRawAsync(packet.ToArray(), cancellationToken);
    }

    private async Task<ObexResponse> ExchangeRawAsync(
        byte[] packet,
        CancellationToken cancellationToken,
        bool connectResponse = false)
    {
        EnsureConnected(allowConnecting: true);
        await output!.WriteAsync(packet, cancellationToken);
        await output.FlushAsync(cancellationToken);

        var header = new byte[3];
        await ReadExactlyAsync(input!, header, cancellationToken);
        var length = BinaryPrimitives.ReadUInt16BigEndian(header.AsSpan(1, 2));
        if (length < 3 || length > 65535)
        {
            throw new InvalidDataException("Le téléphone a renvoyé un paquet OBEX invalide.");
        }

        var bodyLength = length - 3;
        var responseBody = new byte[bodyLength];
        if (bodyLength > 0)
        {
            await ReadExactlyAsync(input!, responseBody, cancellationToken);
        }

        var offset = connectResponse ? 4 : 0;
        if (connectResponse && responseBody.Length < 4)
        {
            throw new InvalidDataException("Réponse OBEX CONNECT incomplète.");
        }

        if (connectResponse)
        {
            var peerMaximum = BinaryPrimitives.ReadUInt16BigEndian(responseBody.AsSpan(2, 2));
            if (peerMaximum >= 255)
            {
                PeerMaximumPacketLength = Math.Min((int)peerMaximum, MaximumPacketLength);
            }
        }

        return new ObexResponse(header[0], ParseHeaders(responseBody, offset));
    }

    private int PeerMaximumPacketLength { get; set; } = MaximumPacketLength;

    private static Dictionary<byte, byte[]> ParseHeaders(byte[] bytes, int offset)
    {
        var headers = new Dictionary<byte, byte[]>();
        while (offset < bytes.Length)
        {
            var id = bytes[offset];
            var kind = id & 0xC0;
            if (kind is 0x00 or 0x40)
            {
                if (offset + 3 > bytes.Length)
                {
                    break;
                }
                var length = BinaryPrimitives.ReadUInt16BigEndian(bytes.AsSpan(offset + 1, 2));
                if (length < 3 || offset + length > bytes.Length)
                {
                    break;
                }
                headers[id] = bytes.AsSpan(offset + 3, length - 3).ToArray();
                offset += length;
            }
            else if (kind == 0x80)
            {
                if (offset + 2 > bytes.Length)
                {
                    break;
                }
                headers[id] = [bytes[offset + 1]];
                offset += 2;
            }
            else
            {
                if (offset + 5 > bytes.Length)
                {
                    break;
                }
                headers[id] = bytes.AsSpan(offset + 1, 4).ToArray();
                offset += 5;
            }
        }

        return headers;
    }

    private static IReadOnlyList<MapListingItem> ParseListing(byte[] xml)
    {
        var document = XDocument.Parse(Encoding.UTF8.GetString(xml));
        var result = new List<MapListingItem>();
        foreach (var element in document.Descendants().Where(item => item.Name.LocalName == "msg"))
        {
            var handle = (string?)element.Attribute("handle");
            if (string.IsNullOrWhiteSpace(handle))
            {
                continue;
            }

            var dateValue = (string?)element.Attribute("datetime");
            var timestamp = ParseMapDate(dateValue);
            result.Add(new MapListingItem(
                handle,
                (string?)element.Attribute("subject") ?? string.Empty,
                timestamp,
                (string?)element.Attribute("sender_name"),
                (string?)element.Attribute("sender_addressing"),
                (string?)element.Attribute("recipient_addressing"),
                string.Equals((string?)element.Attribute("read"), "yes", StringComparison.OrdinalIgnoreCase),
                (string?)element.Attribute("type")));
        }

        return result;
    }

    private static long ParseMapDate(string? value)
    {
        if (string.IsNullOrWhiteSpace(value))
        {
            return DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
        }

        var normalized = value.Trim();
        if (normalized.Length >= 20 && normalized[^5] is '+' or '-' && normalized[^2] != ':')
        {
            normalized = normalized.Insert(normalized.Length - 2, ":");
        }

        if (DateTimeOffset.TryParse(normalized, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var timestamp))
        {
            return timestamp.ToUnixTimeMilliseconds();
        }

        if (DateTime.TryParseExact(
            value,
            "yyyyMMdd'T'HHmmss",
            CultureInfo.InvariantCulture,
            DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal,
            out var fallback))
        {
            return new DateTimeOffset(fallback, TimeSpan.Zero).ToUnixTimeMilliseconds();
        }

        return DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
    }

    private static byte[] CreateBMessage(string recipient, string body)
    {
        var encodedBody = Encoding.UTF8.GetBytes(body);
        var content = Encoding.UTF8.GetString(encodedBody);
        var normalizedBody = content.Replace("\r\n", "\n").Replace("\n", "\r\n");
        var vcard = "BEGIN:VCARD\r\nVERSION:2.1\r\nN:Recipient\r\nTEL:" + EscapeVCard(recipient)
            + "\r\nEND:VCARD\r\n";
        var message = "BEGIN:BMSG\r\nVERSION:1.0\r\nSTATUS:READ\r\nTYPE:SMS_GSM\r\nFOLDER:telecom/msg/outbox\r\n"
            + "BEGIN:BENV\r\n"
            + vcard
            + "BEGIN:BBODY\r\nCHARSET:UTF-8\r\nLENGTH:" + Encoding.UTF8.GetByteCount(normalizedBody).ToString(CultureInfo.InvariantCulture)
            + "\r\nBEGIN:MSG\r\n" + normalizedBody + "\r\nEND:MSG\r\nEND:BBODY\r\nEND:BENV\r\nEND:BMSG\r\n";
        return Encoding.UTF8.GetBytes(message);
    }

    private static string EscapeVCard(string value)
    {
        return value.Replace("\\", "\\\\").Replace(";", "\\;").Replace(",", "\\,").Replace("\r", string.Empty).Replace("\n", string.Empty);
    }

    private byte[] ConnectionHeader()
    {
        return connectionId.HasValue ? ObexBytes.UInt32Header(0xCB, connectionId.Value) : [];
    }

    private static void SetPacketLength(List<byte> packet)
    {
        if (packet.Count > ushort.MaxValue)
        {
            throw new InvalidOperationException("Le paquet OBEX dépasse la taille maximale.");
        }

        packet[1] = (byte)(packet.Count >> 8);
        packet[2] = (byte)(packet.Count & 0xFF);
    }

    private static async Task ReadExactlyAsync(Stream stream, byte[] buffer, CancellationToken cancellationToken)
    {
        var offset = 0;
        while (offset < buffer.Length)
        {
            var read = await stream.ReadAsync(buffer.AsMemory(offset), cancellationToken);
            if (read == 0)
            {
                throw new EndOfStreamException("La connexion Bluetooth a été interrompue.");
            }
            offset += read;
        }
    }

    private static void EnsureSuccess(byte code, string message)
    {
        if (code != ResponseSuccess)
        {
            ThrowObexError(code, message);
        }
    }

    private static void ThrowObexError(byte code, string message)
    {
        throw new InvalidOperationException(message + " (réponse OBEX 0x" + code.ToString("X2", CultureInfo.InvariantCulture) + ").");
    }

    private void EnsureConnected(bool allowConnecting = false)
    {
        if (disposed || output is null || input is null)
        {
            if (!allowConnecting || socket is null)
            {
                throw new InvalidOperationException("Aucune connexion Bluetooth MAP active.");
            }
        }
    }

    private void ThrowIfDisposed()
    {
        ObjectDisposedException.ThrowIf(disposed, this);
    }

    private async Task CloseSocketAsync()
    {
        try
        {
            if (output is not null)
            {
                try
                {
                    var packet = new List<byte> { ObexDisconnect, 0, 0 };
                    if (connectionId.HasValue)
                    {
                        packet.AddRange(ConnectionHeader());
                    }
                    SetPacketLength(packet);
                    await output.WriteAsync(packet.ToArray());
                    await output.FlushAsync();
                }
                catch
                {
                }
            }
        }
        finally
        {
            input?.Dispose();
            output?.Dispose();
            input = null;
            output = null;
            socket?.Dispose();
            socket = null;
            service?.Dispose();
            service = null;
            connectionId = null;
        }
    }

    public async ValueTask DisposeAsync()
    {
        if (disposed)
        {
            return;
        }

        disposed = true;
        await CloseSocketAsync();
    }
}

internal sealed record ObexResponse(byte Code, Dictionary<byte, byte[]> Headers);

internal sealed record MapListingItem(
    string Handle,
    string Subject,
    long Timestamp,
    string? SenderName,
    string? SenderAddress,
    string? RecipientAddress,
    bool Read,
    string? MessageType);

internal static class ObexBytes
{
    public static byte[] Name(string value)
    {
        var bytes = Encoding.BigEndianUnicode.GetBytes(value + "\0");
        var result = new byte[3 + bytes.Length];
        result[0] = 0x01;
        BinaryPrimitives.WriteUInt16BigEndian(result.AsSpan(1, 2), checked((ushort)result.Length));
        bytes.CopyTo(result, 3);
        return result;
    }

    public static byte[] Type(string value)
    {
        var bytes = Encoding.ASCII.GetBytes(value + "\0");
        var result = new byte[3 + bytes.Length];
        result[0] = 0x42;
        BinaryPrimitives.WriteUInt16BigEndian(result.AsSpan(1, 2), checked((ushort)result.Length));
        bytes.CopyTo(result, 3);
        return result;
    }

    public static byte[] ApplicationParameters(byte[] value)
    {
        var result = new byte[3 + value.Length];
        result[0] = 0x4C;
        BinaryPrimitives.WriteUInt16BigEndian(result.AsSpan(1, 2), checked((ushort)result.Length));
        value.CopyTo(result, 3);
        return result;
    }

    public static byte[] Length(uint value)
    {
        var result = new byte[5];
        result[0] = 0xC3;
        BinaryPrimitives.WriteUInt32BigEndian(result.AsSpan(1, 4), value);
        return result;
    }

    public static byte[] UInt32Header(byte id, uint value)
    {
        var result = new byte[5];
        result[0] = id;
        BinaryPrimitives.WriteUInt32BigEndian(result.AsSpan(1, 4), value);
        return result;
    }

    public static byte[] DataHeader(byte id, byte[] value)
    {
        var result = new byte[3 + value.Length];
        result[0] = id;
        BinaryPrimitives.WriteUInt16BigEndian(result.AsSpan(1, 2), checked((ushort)result.Length));
        value.CopyTo(result, 3);
        return result;
    }
}
