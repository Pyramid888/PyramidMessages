using System.Globalization;
using System.Text;
using System.Xml.Linq;
using Windows.Devices.Bluetooth.Rfcomm;
using Windows.Devices.Enumeration;

namespace PyramidMessages.PhoneBridge;

public sealed class MapBridgeService : IAsyncDisposable
{
    private static readonly Guid MasUuid = Guid.Parse("00001132-0000-1000-8000-00805F9B34FB");
    private readonly SemaphoreSlim gate = new(1, 1);
    private MapObexClient? client;
    private MapPhoneInfo? connectedDevice;
    private bool disposed;

    public async Task<IReadOnlyList<MapPhoneInfo>> DiscoverAsync(CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var serviceId = RfcommServiceId.FromUuid(MasUuid);
        var selector = RfcommDeviceService.GetDeviceSelector(serviceId);
        var services = await DeviceInformation.FindAllAsync(selector);
        var results = new List<MapPhoneInfo>();

        foreach (var item in services)
        {
            cancellationToken.ThrowIfCancellationRequested();
            var name = string.IsNullOrWhiteSpace(item.Name) ? "Téléphone Bluetooth" : item.Name.Trim();
            results.Add(new MapPhoneInfo(
                item.Id,
                name,
                name.Contains("iPhone", StringComparison.OrdinalIgnoreCase)
                    || name.Contains("Apple", StringComparison.OrdinalIgnoreCase)));
        }

        return results
            .GroupBy(item => item.Id, StringComparer.OrdinalIgnoreCase)
            .Select(group => group.First())
            .OrderBy(item => item.Name, StringComparer.OrdinalIgnoreCase)
            .ToArray();
    }

    public object GetStatus()
    {
        return new
        {
            connected = client?.IsConnected == true,
            deviceId = connectedDevice?.Id,
            deviceName = connectedDevice?.Name,
            isAppleDevice = connectedDevice?.IsAppleDevice ?? false,
            canSendMessages = connectedDevice?.IsAppleDevice == false
        };
    }

    public async Task<object> ConnectAsync(string deviceId, CancellationToken cancellationToken)
    {
        await gate.WaitAsync(cancellationToken);
        try
        {
            ThrowIfDisposed();
            await DisconnectCoreAsync();

            var deviceService = await RfcommDeviceService.FromIdAsync(deviceId);
            if (deviceService is null)
            {
                throw new InvalidOperationException("Le service de messagerie Bluetooth n’est plus disponible. Vérifiez que le téléphone est associé dans les paramètres Bluetooth de Windows.");
            }

            using (deviceService)
            {
                var access = await deviceService.RequestAccessAsync();
                if (access != DeviceAccessStatus.Allowed)
                {
                    throw new InvalidOperationException("Windows a refusé l’accès au service Bluetooth MAP de ce téléphone.");
                }

                var information = await DeviceInformation.CreateFromIdAsync(deviceId);
                var name = information?.Name;
                if (string.IsNullOrWhiteSpace(name))
                {
                    name = deviceService.Device?.Name;
                }

                var phone = new MapPhoneInfo(
                    deviceId,
                    string.IsNullOrWhiteSpace(name) ? "Téléphone Bluetooth" : name.Trim(),
                    !string.IsNullOrWhiteSpace(name)
                        && (name.Contains("iPhone", StringComparison.OrdinalIgnoreCase)
                            || name.Contains("Apple", StringComparison.OrdinalIgnoreCase)));

                var newClient = new MapObexClient();
                try
                {
                    await newClient.ConnectAsync(deviceService, cancellationToken);
                    client = newClient;
                    connectedDevice = phone;
                    return new
                    {
                        ok = true,
                        device = phone,
                        canSendMessages = !phone.IsAppleDevice,
                        note = phone.IsAppleDevice
                            ? "iOS expose les messages via MAP en lecture et notifications. Apple ne prend pas en charge l’envoi MAP depuis un PC."
                            : "L’envoi est transmis par le service de messagerie du téléphone, sans imposer PyramidMessages comme application SMS par défaut."
                    };
                }
                catch
                {
                    await newClient.DisposeAsync();
                    throw;
                }
            }
        }
        finally
        {
            gate.Release();
        }
    }

    public async Task DisconnectAsync()
    {
        await gate.WaitAsync();
        try
        {
            await DisconnectCoreAsync();
        }
        finally
        {
            gate.Release();
        }
    }

    public async Task<IReadOnlyList<MapMessageRecord>> SyncAsync(int perFolderLimit, CancellationToken cancellationToken)
    {
        await gate.WaitAsync(cancellationToken);
        try
        {
            ThrowIfDisposed();
            var activeClient = client ?? throw new InvalidOperationException("Aucun téléphone MAP n’est connecté.");
            var records = await activeClient.ReadMessagesAsync(perFolderLimit, cancellationToken);
            return records
                .GroupBy(item => item.Handle, StringComparer.Ordinal)
                .Select(group => group.OrderByDescending(item => item.Timestamp).First())
                .OrderBy(item => item.Timestamp)
                .ToArray();
        }
        finally
        {
            gate.Release();
        }
    }

    public async Task<SendMessageResult> SendMessageAsync(
        string recipient,
        string body,
        CancellationToken cancellationToken)
    {
        await gate.WaitAsync(cancellationToken);
        try
        {
            ThrowIfDisposed();
            if (connectedDevice?.IsAppleDevice == true)
            {
                return new SendMessageResult(
                    false,
                    "iOS ne permet pas l’envoi de messages par le profil Bluetooth MAP. La réception et la synchronisation restent disponibles.");
            }

            var activeClient = client ?? throw new InvalidOperationException("Aucun téléphone MAP n’est connecté.");
            await activeClient.SendMessageAsync(recipient, body, cancellationToken);
            return new SendMessageResult(true, "Message accepté par le téléphone.");
        }
        finally
        {
            gate.Release();
        }
    }

    private async Task DisconnectCoreAsync()
    {
        var previous = client;
        client = null;
        connectedDevice = null;
        if (previous is not null)
        {
            await previous.DisposeAsync();
        }
    }

    private void ThrowIfDisposed()
    {
        ObjectDisposedException.ThrowIf(disposed, this);
    }

    public async ValueTask DisposeAsync()
    {
        if (disposed)
        {
            return;
        }

        await gate.WaitAsync();
        try
        {
            if (disposed)
            {
                return;
            }

            disposed = true;
            await DisconnectCoreAsync();
        }
        finally
        {
            gate.Release();
            gate.Dispose();
        }
    }
}

public sealed record MapPhoneInfo(string Id, string Name, bool IsAppleDevice);

public sealed record SendMessageResult(bool Ok, string Message);

public sealed record MapMessageRecord(
    string Handle,
    string Folder,
    string Address,
    string Subject,
    string Body,
    long Timestamp,
    bool Outgoing,
    bool Read,
    string? SenderName,
    string? MessageType);
