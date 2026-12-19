using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using PyramidMessages.PhoneBridge;

var portText = Environment.GetEnvironmentVariable("PYRAMID_MESSAGES_BRIDGE_PORT");
var token = Environment.GetEnvironmentVariable("PYRAMID_MESSAGES_BRIDGE_TOKEN");
if (!int.TryParse(portText, out var port) || port is < 1024 or > 65535)
{
    return;
}

if (string.IsNullOrWhiteSpace(token) || token.Length < 32)
{
    return;
}

var builder = WebApplication.CreateBuilder(args);
builder.WebHost.UseUrls("http://127.0.0.1:" + port.ToString(System.Globalization.CultureInfo.InvariantCulture));
builder.Services.ConfigureHttpJsonOptions(options =>
{
    options.SerializerOptions.PropertyNamingPolicy = JsonNamingPolicy.CamelCase;
});
builder.Services.AddSingleton<MapBridgeService>();

var app = builder.Build();
app.Use(async (context, next) =>
{
    if (!IPAddress.TryParse(context.Connection.LocalIpAddress?.ToString(), out var localAddress)
        || !IPAddress.IsLoopback(localAddress))
    {
        context.Response.StatusCode = StatusCodes.Status403Forbidden;
        return;
    }

    var header = context.Request.Headers.Authorization.ToString();
    var prefix = "Bearer ";
    if (!header.StartsWith(prefix, StringComparison.OrdinalIgnoreCase))
    {
        context.Response.StatusCode = StatusCodes.Status401Unauthorized;
        return;
    }

    var supplied = Encoding.UTF8.GetBytes(header[prefix.Length..]);
    var expected = Encoding.UTF8.GetBytes(token);
    if (supplied.Length != expected.Length || !CryptographicOperations.FixedTimeEquals(supplied, expected))
    {
        context.Response.StatusCode = StatusCodes.Status401Unauthorized;
        return;
    }

    await next();
});

app.MapGet("/health", () => Results.Ok(new { ok = true, protocol = "MAP/OBEX" }));
app.MapGet("/devices", async (MapBridgeService bridge, CancellationToken cancellationToken) =>
{
    var devices = await bridge.DiscoverAsync(cancellationToken);
    return Results.Ok(new { devices, count = devices.Count });
});
app.MapGet("/status", (MapBridgeService bridge) =>
{
    return Results.Ok(bridge.GetStatus());
});
app.MapPost("/connect", async (ConnectRequest request, MapBridgeService bridge, CancellationToken cancellationToken) =>
{
    if (string.IsNullOrWhiteSpace(request.DeviceId))
    {
        return Results.BadRequest(new { error = "Identifiant Bluetooth manquant." });
    }

    try
    {
        var result = await bridge.ConnectAsync(request.DeviceId, cancellationToken);
        return Results.Ok(result);
    }
    catch (Exception exception)
    {
        return Results.Problem(exception.Message, statusCode: StatusCodes.Status502BadGateway);
    }
});
app.MapPost("/disconnect", async (MapBridgeService bridge) =>
{
    await bridge.DisconnectAsync();
    return Results.Ok(new { ok = true });
});
app.MapPost("/sync", async (SyncRequest request, MapBridgeService bridge, CancellationToken cancellationToken) =>
{
    try
    {
        var messages = await bridge.SyncAsync(Math.Clamp(request.Limit, 1, 100), cancellationToken);
        return Results.Ok(new { messages, count = messages.Count, device = bridge.GetStatus() });
    }
    catch (Exception exception)
    {
        return Results.Problem(exception.Message, statusCode: StatusCodes.Status502BadGateway);
    }
});
app.MapPost("/send", async (SendMessageRequest request, MapBridgeService bridge, CancellationToken cancellationToken) =>
{
    if (string.IsNullOrWhiteSpace(request.Recipient) || string.IsNullOrWhiteSpace(request.Body))
    {
        return Results.BadRequest(new { error = "Destinataire ou message manquant." });
    }

    try
    {
        var result = await bridge.SendMessageAsync(request.Recipient, request.Body, cancellationToken);
        return result.Ok ? Results.Ok(result) : Results.BadRequest(result);
    }
    catch (Exception exception)
    {
        return Results.Problem(exception.Message, statusCode: StatusCodes.Status502BadGateway);
    }
});

app.Lifetime.ApplicationStopping.Register(() =>
{
    try
    {
        app.Services.GetRequiredService<MapBridgeService>().DisposeAsync().AsTask().GetAwaiter().GetResult();
    }
    catch
    {
    }
});

await app.RunAsync();

public sealed record ConnectRequest(string DeviceId);
public sealed record SyncRequest(int Limit = 40);
public sealed record SendMessageRequest(string Recipient, string Body);
