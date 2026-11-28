using System.Data;
using System.Text;
using CoreUp.Application;
using CoreUp.Domain;
using CoreUp.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using Npgsql;
using QRCoder;

namespace CoreUp.Infrastructure.Premium;

public sealed record PaymentOrderResponse(Guid Id, string Provider, string Product, long Amount,
    string Currency, string Status, DateTime ExpiresAtUtc, string? CheckoutUrl, DateTime? VerifiedAtUtc,
    string? TransferReference, BankTransferInstructions? Transfer, string? SandboxQrPath, string? QrPayload);
public sealed record BankTransferInstructions(string Bank, string Account, string AccountName, string QrPath);
public sealed record PaymentOfferResponse(bool Available, string Mode, long? Amount, int? EntitlementDays,
    PaymentOrderResponse? OpenOrder);

public sealed class PremiumPaymentService(CoreUpDbContext db, TimeProvider clock, IHostEnvironment environment,
    IOptions<PremiumPaymentOptions> options, IPremiumPaymentProvider provider,
    IEnumerable<IPremiumBankTransferSource> bankSources, ITingoSheetOrderReview sheetReview,
    ILogger<PremiumPaymentService> logger)
{
    private const string BankProvider = "TpBankTransfer";
    private const string ReceivingBank = "TPBank";
    private const int SandboxOrderMinutes = 15;

    public async Task<PaymentOfferResponse> GetOfferAsync(Guid userId, CancellationToken ct)
    {
        var mode = CheckoutMode();
        var now = clock.GetUtcNow().UtcDateTime;
        if (mode is null)
        {
            if (!environment.IsDevelopment()) return new(false, "Unavailable", null, null, null);
            var connection = new NpgsqlConnectionStringBuilder(db.Database.GetConnectionString());
            logger.LogInformation(
                "Premium checkout unavailable. Local database: {LocalDatabase}, sandbox enabled: {SandboxEnabled}, sandbox database allowed: {SandboxDatabase}, sandbox key configured: {SandboxKeyConfigured}, bank checkout requested: {BankRequested}, verified bank source: {VerifiedBankSource}",
                IsLocalDatabase(connection), options.Value.EnableDevelopmentSandbox, IsSandboxDatabase(connection.Database),
                Encoding.UTF8.GetByteCount(options.Value.SandboxWebhookKey) >= 32, options.Value.EnableInternalBankTransfer,
                bankSources.Count() == 1 && BankSource().CanVerifyTransactions);
            var reviewOrder = BankReviewEnabled() && !await HasPremium(userId, now, ct)
                ? await DisplayOrder(userId, BankProvider, now, ct) : null;
            return new(false, "Unavailable", options.Value.BankTransferPriceVnd, options.Value.BankTransferEntitlementDays,
                reviewOrder is null ? null : Map(reviewOrder, now, showTransfer: false));
        }
        if (await HasPremium(userId, now, ct)) return new(false, mode, null, null, null);
        var open = await DisplayOrder(userId, mode, now, ct);
        var bank = mode == BankProvider;
        return new(true, mode, bank ? options.Value.BankTransferPriceVnd : options.Value.SandboxPriceVnd,
            bank ? options.Value.BankTransferEntitlementDays : 30, open is null ? null : Map(open, now));
    }

    public async Task<PaymentOrderResponse> CreateAsync(Guid userId, CancellationToken ct)
    {
        var mode = CheckoutMode() ?? throw new AppException(503, "Thanh toán Premium hiện chưa có cấu hình đã xác minh.");
        var now = clock.GetUtcNow().UtcDateTime;
        if (await HasPremium(userId, now, ct)) throw new AppException(409, "Quyền Premium đang có hiệu lực.");
        var existing = await OpenOrder(userId, mode, now, ct);
        if (existing is not null) return Map(existing, now);

        var bank = mode == BankProvider;
        var settings = options.Value;
        var order = new PremiumPaymentOrder
        {
            Id = Guid.NewGuid(), UserId = userId, Provider = mode,
            Product = bank ? "PremiumBankTransfer" : "PremiumSandbox30Days",
            Amount = bank ? settings.BankTransferPriceVnd : settings.SandboxPriceVnd,
            Currency = "VND", EntitlementDays = bank ? settings.BankTransferEntitlementDays : 30,
            CreatedAtUtc = now, ExpiresAtUtc = now.AddMinutes(bank ? settings.BankTransferOrderMinutes : SandboxOrderMinutes)
        };
        if (bank)
        {
            order.ProviderOrderReference = BankTransferReference.Create();
            order.ReceivingAccount = settings.BankTransferReceivingAccount!.Trim();
            order.ReceivingName = settings.BankTransferReceivingName!.Trim();
        }
        else
        {
            var checkout = await provider.CreateAsync(order, ct);
            order.ProviderOrderReference = checkout.OrderReference;
            order.CheckoutUrl = checkout.CheckoutUrl;
        }

        return await WithPaymentTransaction(async () =>
        {
            now = clock.GetUtcNow().UtcDateTime;
            if (await HasPremium(userId, now, ct)) throw new AppException(409, "Quyền Premium đang có hiệu lực.");
            var pending = await OpenOrder(userId, mode, now, ct);
            if (pending is not null) return Map(pending, now);
            if (order.ExpiresAtUtc <= now) throw new AppException(503, "Không thể tạo đơn trong thời hạn thanh toán.");
            db.PremiumPaymentOrders.Add(order);
            await db.SaveChangesAsync(ct);
            return Map(order, now);
        }, ct);
    }

    public async Task<PaymentOrderResponse> GetAsync(Guid userId, Guid id, CancellationToken ct)
    {
        var order = await Find(userId, id, ct);
        return Map(order, clock.GetUtcNow().UtcDateTime, CheckoutMode() == order.Provider);
    }

    public async Task<byte[]> GetQrAsync(Guid userId, Guid id, CancellationToken ct)
    {
        var order = await Find(userId, id, ct);
        var mode = CheckoutMode();
        if (mode is null || mode != order.Provider)
            throw new AppException(503, "QR của đơn hiện chưa khả dụng.");
        if (order.State != PaymentOrderState.Pending || order.ExpiresAtUtc <= clock.GetUtcNow().UtcDateTime ||
            order.ProviderOrderReference is not { } reference)
            throw new AppException(404, "QR của đơn không còn khả dụng.");

        var payload = QrPayload(order, reference)
            ?? throw new AppException(404, "QR của đơn không còn khả dụng.");
        return PngByteQRCodeHelper.GetQRCode(payload, QRCodeGenerator.ECCLevel.M, 8);
    }

    public Task<PaymentOrderResponse> CancelAsync(Guid userId, Guid id, CancellationToken ct) =>
        WithPaymentTransaction(async () =>
    {
        var order = await Find(userId, id, ct);
        if (order.Provider == BankProvider)
            throw new AppException(409, "Đơn chuyển khoản chờ hết hạn hoặc đối soát giao dịch.");
        EnsureSandbox();
        var now = clock.GetUtcNow().UtcDateTime;
        if (order.State == PaymentOrderState.Paid) throw new AppException(409, "Đơn đã được xác minh.");
        if (order.State == PaymentOrderState.Pending && order.ExpiresAtUtc > now)
        {
            order.State = PaymentOrderState.Cancelled;
            await db.SaveChangesAsync(ct);
        }
        return Map(order, now);
    }, ct);

    public async Task<PaymentOrderResponse> ReconcileAsync(Guid userId, Guid id, CancellationToken ct)
    {
        var order = await Find(userId, id, ct);
        if (order.Provider == BankProvider)
        {
            var canSettle = CheckoutMode() == BankProvider;
            if (order.State != PaymentOrderState.Pending)
                return Map(order, clock.GetUtcNow().UtcDateTime, canSettle);
            if (canSettle) return await ReconcileBankTransfer(order, ct);
            return await ReviewTingoCandidates(order, ct);
        }
        EnsureSandbox();
        var receipt = await provider.GetStatusAsync(order, ct);
        if (receipt is null) return Map(order, clock.GetUtcNow().UtcDateTime, CheckoutMode() == order.Provider);
        if (receipt.OrderId != id) throw new AppException(422, "Biên nhận thuộc đơn khác.");
        return await VerifyAsync(receipt, ct);
    }

    public async Task<PaymentOrderResponse> ReceiveAsync(byte[] body, string? timestamp, string? signature, CancellationToken ct)
    {
        EnsureSandbox();
        return await VerifyAsync(provider.Authenticate(body, timestamp, signature), ct);
    }

    // Invoked by the local operator CLI only. The same settlement code is used for signed fixtures.
    public async Task<PaymentOrderResponse> ConfirmSandboxAsync(Guid id, CancellationToken ct)
    {
        EnsureSandbox();
        var order = await db.PremiumPaymentOrders.AsNoTracking()
            .SingleOrDefaultAsync(x => x.Id == id && x.Provider == provider.Name, ct)
            ?? throw new AppException(404, "Không tìm thấy đơn sandbox.");
        var now = clock.GetUtcNow();
        if (order.State == PaymentOrderState.Paid) return Map(order, now.UtcDateTime);
        if (order.State != PaymentOrderState.Pending || order.ExpiresAtUtc <= now.UtcDateTime)
            throw new AppException(409, "Đơn sandbox đã đóng hoặc hết hạn.");
        return await VerifyAsync(new VerifiedPayment(order.Id, order.ProviderOrderReference!,
            $"sandbox-cli:{order.Id:N}", "Paid", order.Amount, order.Currency, now), ct);
    }

    private async Task<PaymentOrderResponse> ReviewTingoCandidates(PremiumPaymentOrder order, CancellationToken ct)
    {
        if (!BankReviewEnabled() || order.ProviderOrderReference is not { } reference ||
            !BankTransferReference.IsCompleteCode(reference))
            return Map(order, clock.GetUtcNow().UtcDateTime, showTransfer: false);
        var candidates = await sheetReview.FindCandidatesAsync(reference, ct);
        if (!candidates.Any(x => string.Equals(x.Reference, reference, StringComparison.OrdinalIgnoreCase)))
            return Map(order, clock.GetUtcNow().UtcDateTime, showTransfer: false);

        db.Entry(order).State = EntityState.Detached;
        return await WithPaymentTransaction(async () =>
        {
            var current = await Find(order.UserId, order.Id, ct);
            if (current.State == PaymentOrderState.Pending && current.Provider == BankProvider &&
                current.ProviderOrderReference == reference)
            {
                current.State = PaymentOrderState.NeedsReview;
                await db.SaveChangesAsync(ct);
            }
            return Map(current, clock.GetUtcNow().UtcDateTime, showTransfer: false);
        }, ct);
    }

    private Task<PaymentOrderResponse> VerifyAsync(VerifiedPayment receipt, CancellationToken ct) =>
        WithPaymentTransaction(async () =>
    {
        var now = clock.GetUtcNow().UtcDateTime;
        var order = await db.PremiumPaymentOrders.SingleOrDefaultAsync(x => x.Id == receipt.OrderId && x.Provider == provider.Name, ct)
            ?? throw new AppException(404, "Không tìm thấy đơn cho thông báo.");
        if (receipt.ProviderOrderReference != order.ProviderOrderReference || receipt.Amount != order.Amount ||
            receipt.Currency != order.Currency || receipt.Status != "Paid" ||
            string.IsNullOrWhiteSpace(receipt.TransactionReference) || receipt.TransactionReference.Length > 120 ||
            receipt.TransactionReference != receipt.TransactionReference.Trim() ||
            receipt.PaidAtUtc.UtcDateTime < order.CreatedAtUtc.AddSeconds(-1) ||
            receipt.PaidAtUtc.UtcDateTime > now || receipt.PaidAtUtc.UtcDateTime >= order.ExpiresAtUtc)
            throw new AppException(422, "Thông tin thanh toán không khớp đơn hàng.");
        if (order.State == PaymentOrderState.Paid && order.TransactionReference == receipt.TransactionReference) return Map(order, now);
        if (order.State != PaymentOrderState.Pending || order.ExpiresAtUtc <= now ||
            await HasPremium(order.UserId, now, ct) ||
            await db.PremiumPaymentOrders.AnyAsync(x => x.Provider == order.Provider && x.TransactionReference == receipt.TransactionReference, ct))
            throw new AppException(409, "Đơn đã đóng, hết hạn hoặc mã giao dịch đã được sử dụng.");
        return await GrantAsync(order, receipt.TransactionReference, PremiumSource.SandboxBankTransfer, now, ct);
    }, ct);

    private async Task<PaymentOrderResponse> ReconcileBankTransfer(PremiumPaymentOrder order, CancellationToken ct)
    {
        var rows = await BankSource().FindTransfersAsync(order, ct);
        if (rows.Count == 0) return Map(order, clock.GetUtcNow().UtcDateTime);
        var id = order.Id;
        var user = order.UserId;
        db.Entry(order).State = EntityState.Detached;
        return await WithPaymentTransaction(async () =>
        {
            var current = await Find(user, id, ct);
            var now = clock.GetUtcNow().UtcDateTime;
            if (current.State != PaymentOrderState.Pending) return Map(current, now);
            // Duplicate rows are acceptable only when the authenticated evidence agrees in every field.
            var evidence = rows.Distinct().Take(2).ToArray();
            var row = evidence[0];
            var reference = current.ProviderOrderReference!;
            var codes = BankTransferReference.InContent().Matches(row.Content ?? "").Select(x => x.Value).Distinct(StringComparer.OrdinalIgnoreCase).ToArray();
            if (evidence.Length != 1 || !row.IsAuthenticated || !row.IsIncoming ||
                !IsTransactionId(row.TransactionId) || codes.Length != 1 || !string.Equals(codes[0], reference, StringComparison.OrdinalIgnoreCase) ||
                row.Amount != current.Amount || row.Currency != current.Currency || row.ReceivingBank != ReceivingBank ||
                row.ReceivingAccount != current.ReceivingAccount || row.PaidAtUtc is not { } paid ||
                paid.UtcDateTime < current.CreatedAtUtc || paid.UtcDateTime >= current.ExpiresAtUtc || paid.UtcDateTime > now ||
                await HasPremium(user, now, ct) ||
                await db.PremiumPaymentOrders.AnyAsync(x => x.Provider == BankProvider && x.TransactionReference == row.TransactionId, ct))
            {
                current.State = PaymentOrderState.NeedsReview;
                await db.SaveChangesAsync(ct);
                return Map(current, now);
            }
            return await GrantAsync(current, row.TransactionId!, PremiumSource.BankTransfer, now, ct);
        }, ct);
    }

    private static bool IsTransactionId(string? value) =>
        !string.IsNullOrWhiteSpace(value) && value.Length <= 120 && value == value.Trim();

    private async Task<PaymentOrderResponse> WithPaymentTransaction(Func<Task<PaymentOrderResponse>> action, CancellationToken ct)
    {
        for (var attempt = 0; ; attempt++)
        {
            try
            {
                await using var tx = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
                var result = await action();
                await tx.CommitAsync(ct);
                return result;
            }
            catch (Exception ex) when ((ex.GetBaseException() as PostgresException)?.SqlState
                is PostgresErrorCodes.SerializationFailure or PostgresErrorCodes.UniqueViolation)
            {
                db.ChangeTracker.Clear();
                if (attempt >= 1) throw new AppException(409, "Đơn đang được xử lý. Hãy tải lại trạng thái.");
            }
        }
    }

    private async Task<PaymentOrderResponse> GrantAsync(PremiumPaymentOrder order, string transactionReference,
        PremiumSource source, DateTime now, CancellationToken ct)
    {
        if (!await db.Users.AnyAsync(x => x.Id == order.UserId && x.AccountState == "Active", ct))
            throw new AppException(409, "Tài khoản của đơn không có hiệu lực.");

        var entitlement = await db.PremiumEntitlements.SingleOrDefaultAsync(x => x.UserId == order.UserId, ct);
        var previous = entitlement?.Status.ToString() ?? "Free";
        if (entitlement is null)
        {
            entitlement = new() { Id = Guid.NewGuid(), UserId = order.UserId, CreatedAt = now };
            db.PremiumEntitlements.Add(entitlement);
        }
        if (entitlement.Revision > 0 && entitlement.Status == PremiumStatus.Active &&
            (entitlement.ExpiresAt is null || entitlement.ExpiresAt > now))
            throw new AppException(409, "Quyền Premium đã có hiệu lực.");
        entitlement.Source = source;
        entitlement.Status = PremiumStatus.Active;
        entitlement.GrantedAt = now;
        entitlement.ExpiresAt = now.AddDays(order.EntitlementDays);
        entitlement.GrantedByAdminId = null;
        entitlement.RevokedByAdminId = null;
        entitlement.RevokedAt = null;
        entitlement.RevocationReason = null;
        entitlement.UpdatedAt = now;
        entitlement.Revision++;
        order.State = PaymentOrderState.Paid;
        order.TransactionReference = transactionReference;
        order.VerifiedAtUtc = now;
        db.AdminAuditEvents.Add(new() { Id = Guid.NewGuid(), TargetUserId = order.UserId,
            Action = source == PremiumSource.BankTransfer ? "BankTransferVerified" : "SandboxPaymentVerified", PreviousState = previous, NewState = entitlement.Source.ToString(),
            Reason = order.Id.ToString(), CreatedAt = now });
        await db.SaveChangesAsync(ct);
        return Map(order, now);
    }

    private async Task<PremiumPaymentOrder> Find(Guid user, Guid id, CancellationToken ct) =>
        await db.PremiumPaymentOrders.SingleOrDefaultAsync(x => x.UserId == user && x.Id == id, ct)
        ?? throw new AppException(404, "Không tìm thấy đơn.");

    private async Task<PremiumPaymentOrder?> DisplayOrder(Guid user, string mode, DateTime now, CancellationToken ct) =>
        await OpenOrder(user, mode, now, ct) ?? await db.PremiumPaymentOrders.AsNoTracking()
            .Where(x => x.UserId == user && x.Provider == mode && x.State == PaymentOrderState.Pending)
            .OrderByDescending(x => x.CreatedAtUtc).FirstOrDefaultAsync(ct);

    private Task<PremiumPaymentOrder?> OpenOrder(Guid user, string mode, DateTime now, CancellationToken ct) =>
        db.PremiumPaymentOrders.AsNoTracking().Where(x => x.UserId == user && x.Provider == mode &&
            (x.State == PaymentOrderState.Pending && x.ExpiresAtUtc > now || x.State == PaymentOrderState.NeedsReview))
            .OrderByDescending(x => x.CreatedAtUtc).FirstOrDefaultAsync(ct);

    private Task<bool> HasPremium(Guid user, DateTime now, CancellationToken ct) =>
        db.PremiumEntitlements.AnyAsync(x => x.UserId == user && x.Status == PremiumStatus.Active &&
            (x.ExpiresAt == null || x.ExpiresAt > now), ct);

    private string? CheckoutMode()
    {
        if (!environment.IsDevelopment()) return null; // Internal checkout only.
        var settings = options.Value;
        var connection = new NpgsqlConnectionStringBuilder(db.Database.GetConnectionString());
        if (!IsLocalDatabase(connection)) return null;
        if (settings.EnableInternalBankTransfer)
            return bankSources.Count() == 1 && BankSource().CanVerifyTransactions && settings.BankTransferPriceVnd is > 0 and <= 9_999_999_999_999 &&
                settings.BankTransferEntitlementDays is > 0 and <= 3650 && settings.BankTransferOrderMinutes is > 0 and <= 1440 &&
                settings.BankTransferReceivingAccount?.Trim() is { Length: >= 5 and <= 19 } account && account.All(char.IsAsciiDigit) &&
                settings.BankTransferReceivingName?.Trim() is { Length: > 0 and <= 120 } ? BankProvider : null;
        return SandboxEnabled(connection) ? provider.Name : null;
    }

    private bool BankReviewEnabled() => environment.IsDevelopment() && sheetReview.Enabled &&
        new NpgsqlConnectionStringBuilder(db.Database.GetConnectionString()).Host is ("localhost" or "127.0.0.1" or "::1");

    private IPremiumBankTransferSource BankSource() => bankSources.Single();

    private static bool IsLocalDatabase(NpgsqlConnectionStringBuilder connection) =>
        connection.Host is "localhost" or "127.0.0.1" or "::1";

    private bool IsSandboxDatabase(string? database) =>
        database is not null &&
        (database.StartsWith("coreup_test_", StringComparison.Ordinal) ||
         database.StartsWith("coreup_demo_", StringComparison.Ordinal) &&
         string.Equals(database, options.Value.SandboxDevelopmentDatabase, StringComparison.Ordinal));

    private bool SandboxEnabled(NpgsqlConnectionStringBuilder connection) =>
        environment.IsDevelopment() && IsLocalDatabase(connection) && IsSandboxDatabase(connection.Database) &&
        options.Value.EnableDevelopmentSandbox && options.Value.SandboxPriceVnd > 0 &&
        Encoding.UTF8.GetByteCount(options.Value.SandboxWebhookKey) >= 32;

    private void EnsureSandbox()
    {
        if (!SandboxEnabled(new NpgsqlConnectionStringBuilder(db.Database.GetConnectionString())))
            throw new AppException(503, "Thanh toán mô phỏng tạm thời chưa khả dụng.");
    }

    private static PaymentOrderResponse Map(PremiumPaymentOrder order, DateTime now, bool showTransfer = true)
    {
        var status = order.State == PaymentOrderState.Pending && order.ExpiresAtUtc <= now ? "Expired" : order.State.ToString();
        var transfer = showTransfer && status == "Pending" && order.Provider == BankProvider &&
            order.ReceivingAccount is { } account && order.ReceivingName is { } name
            ? new BankTransferInstructions(ReceivingBank, account, name, $"/api/premium/payments/orders/{order.Id}/qr") : null;
        var sandboxQrPath = showTransfer && status == "Pending" && order.Provider == "LocalSandbox"
            ? $"/api/premium/payments/orders/{order.Id}/qr" : null;
        var qrPayload = (transfer is not null || sandboxQrPath is not null) && order.ProviderOrderReference is { } reference
            ? QrPayload(order, reference) : null;
        return new(order.Id, order.Provider, order.Product, order.Amount, order.Currency,
            status, order.ExpiresAtUtc, order.Provider == BankProvider ? null : order.CheckoutUrl, order.VerifiedAtUtc,
            order.ProviderOrderReference, transfer, sandboxQrPath, qrPayload);
    }

    private static string? QrPayload(PremiumPaymentOrder order, string reference) => order.Provider switch
    {
        "LocalSandbox" => $"COREUP-SANDBOX:{reference}",
        BankProvider when order.ReceivingAccount is { } account => TpBankVietQr.Payload(account, order.Amount, reference),
        _ => null
    };
}
