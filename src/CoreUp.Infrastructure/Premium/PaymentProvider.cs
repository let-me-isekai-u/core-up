using System.Globalization;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using CoreUp.Application;
using CoreUp.Domain;
using Microsoft.Extensions.Options;

namespace CoreUp.Infrastructure.Premium;

public sealed class PremiumPaymentOptions
{
    public bool EnableInternalBankTransfer { get; set; }
    public long BankTransferPriceVnd { get; set; } = 10_000;
    public int BankTransferEntitlementDays { get; set; } = 30;
    public int BankTransferOrderMinutes { get; set; } = 15;
    public string? BankTransferReceivingAccount { get; set; }
    public string? BankTransferReceivingName { get; set; }
    public bool EnableDevelopmentSandbox { get; set; }
    public string? SandboxDevelopmentDatabase { get; set; }
    public long SandboxPriceVnd { get; set; } = 10_000;
    public string SandboxWebhookKey { get; set; } = "";
    public string? SandboxReceiptDirectory { get; set; }
}

public sealed record ProviderCheckout(string OrderReference, string? CheckoutUrl);
public sealed record VerifiedPayment(Guid OrderId, string ProviderOrderReference, string TransactionReference,
    string Status, long Amount, string Currency, DateTimeOffset PaidAtUtc);

public interface IPremiumPaymentProvider
{
    string Name { get; }
    Task<ProviderCheckout> CreateAsync(PremiumPaymentOrder order, CancellationToken ct);
    VerifiedPayment Authenticate(ReadOnlySpan<byte> body, string? timestamp, string? signature);
    Task<VerifiedPayment?> GetStatusAsync(PremiumPaymentOrder order, CancellationToken ct);
}

// Server-only adapter boundary. An implementation must authenticate and validate provenance
// before setting IsAuthenticated, and must surface conflicting or incomplete candidates.
public interface IPremiumBankTransferSource
{
    // Access to a sheet or document is not proof of authenticated transaction provenance.
    bool CanVerifyTransactions => false;
    Task<IReadOnlyList<BankTransferEvidence>> FindTransfersAsync(PremiumPaymentOrder order, CancellationToken ct);
}

public sealed record BankTransferEvidence(bool IsAuthenticated, bool IsIncoming, string? TransactionId,
    string? Content, long Amount, string? Currency, string? ReceivingBank, string? ReceivingAccount,
    DateTimeOffset? PaidAtUtc);

public sealed class LocalSandboxPaymentProvider(IOptions<PremiumPaymentOptions> options, TimeProvider clock)
    : IPremiumPaymentProvider
{
    public string Name => "LocalSandbox";
    internal const int PayloadLimit = 8192;
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);

    public Task<ProviderCheckout> CreateAsync(PremiumPaymentOrder order, CancellationToken ct)
    {
        EnsureKey();
        return Task.FromResult(new ProviderCheckout(BankTransferReference.Create(), null));
    }

    public VerifiedPayment Authenticate(ReadOnlySpan<byte> body, string? timestamp, string? signature)
    {
        var key = EnsureKey();
        if (body.Length is 0 or > PayloadLimit || timestamp is null || timestamp.Length > 14 ||
            !long.TryParse(timestamp, NumberStyles.None, CultureInfo.InvariantCulture, out var seconds) ||
            Math.Abs((decimal)clock.GetUtcNow().ToUnixTimeSeconds() - seconds) > 300 ||
            signature is null || signature.Length != 64 || signature.Any(x => !Uri.IsHexDigit(x)))
            throw new AppException(401, "Thông báo nhà cung cấp không hợp lệ.");
        var prefix = Encoding.ASCII.GetBytes(timestamp + ".");
        var message = new byte[prefix.Length + body.Length];
        prefix.CopyTo(message, 0);
        body.CopyTo(message.AsSpan(prefix.Length));
        if (!CryptographicOperations.FixedTimeEquals(HMACSHA256.HashData(key, message), Convert.FromHexString(signature)))
            throw new AppException(401, "Chữ ký nhà cung cấp không hợp lệ.");
        try
        {
            return JsonSerializer.Deserialize<VerifiedPayment>(body, JsonOptions)
                ?? throw new AppException(400, "Thiếu nội dung nhà cung cấp.");
        }
        catch (JsonException)
        {
            throw new AppException(400, "Nội dung nhà cung cấp không hợp lệ.");
        }
    }

    public async Task<VerifiedPayment?> GetStatusAsync(PremiumPaymentOrder order, CancellationToken ct)
    {
        var directory = options.Value.SandboxReceiptDirectory;
        if (string.IsNullOrWhiteSpace(directory)) return null;
        var file = Path.Combine(directory, $"{order.Id:N}.json");
        try
        {
            await using var stream = File.OpenRead(file);
            if (stream.Length > PayloadLimit * 2)
                throw new AppException(502, "Biên nhận sandbox không hợp lệ.");
            var receipt = await JsonSerializer.DeserializeAsync<SignedReceipt>(stream, JsonOptions, ct);
            if (string.IsNullOrWhiteSpace(receipt?.BodyBase64))
                throw new AppException(502, "Thiếu biên nhận sandbox.");
            return Authenticate(Convert.FromBase64String(receipt.BodyBase64), receipt.Timestamp, receipt.Signature);
        }
        catch (IOException ex) when (ex is FileNotFoundException or DirectoryNotFoundException)
        {
            return null;
        }
        catch (Exception ex) when (ex is FormatException or JsonException)
        {
            throw new AppException(502, "Biên nhận sandbox không hợp lệ.");
        }
    }

    private byte[] EnsureKey()
    {
        var key = Encoding.UTF8.GetBytes(options.Value.SandboxWebhookKey);
        if (key.Length < 32) throw new AppException(503, "Chưa cấu hình khóa webhook sandbox.");
        return key;
    }

    private sealed record SignedReceipt(string BodyBase64, string Timestamp, string Signature);
}
