using System.Data;
using CoreUp.Application;
using CoreUp.Domain;
using CoreUp.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Options;

namespace CoreUp.Infrastructure.Premium;

public sealed record PaymentOrderResponse(Guid Id, string Provider, string Product, long Amount,
    string Currency, string Status, DateTime ExpiresAtUtc, string? CheckoutUrl, DateTime? VerifiedAtUtc);

public sealed class PremiumPaymentService(CoreUpDbContext db, TimeProvider clock, IHostEnvironment environment,
    IOptions<PremiumPaymentOptions> options, IPremiumPaymentProvider provider)
{
    public async Task<PaymentOrderResponse> CreateAsync(Guid userId, CancellationToken ct)
    {
        EnsureSandbox();
        var now = clock.GetUtcNow().UtcDateTime;
        var order = new PremiumPaymentOrder
        {
            Id = Guid.NewGuid(), UserId = userId, Provider = provider.Name, Product = "PremiumSandbox30Days",
            Amount = options.Value.SandboxPriceVnd, Currency = "VND", EntitlementDays = 30,
            CreatedAtUtc = now, ExpiresAtUtc = now.AddMinutes(30)
        };
        var checkout = await provider.CreateAsync(order, ct);
        order.ProviderOrderReference = checkout.OrderReference;
        order.CheckoutUrl = checkout.CheckoutUrl;
        db.PremiumPaymentOrders.Add(order);
        await db.SaveChangesAsync(ct);
        return Map(order, now);
    }

    public async Task<PaymentOrderResponse> GetAsync(Guid userId, Guid id, CancellationToken ct)
    {
        EnsureSandbox();
        return Map(await Find(userId, id, ct), clock.GetUtcNow().UtcDateTime);
    }

    public async Task<PaymentOrderResponse> CancelAsync(Guid userId, Guid id, CancellationToken ct)
    {
        EnsureSandbox();
        var order = await Find(userId, id, ct);
        var now = clock.GetUtcNow().UtcDateTime;
        if (order.State == PaymentOrderState.Paid) throw new AppException(409, "Đơn đã được xác minh.");
        if (order.State == PaymentOrderState.Pending && order.ExpiresAtUtc > now)
        {
            order.State = PaymentOrderState.Cancelled;
            await db.SaveChangesAsync(ct);
        }
        return Map(order, now);
    }

    public async Task<PaymentOrderResponse> ReconcileAsync(Guid userId, Guid id, CancellationToken ct)
    {
        EnsureSandbox();
        var order = await Find(userId, id, ct);
        var receipt = await provider.GetStatusAsync(order, ct);
        if (receipt is null) return Map(order, clock.GetUtcNow().UtcDateTime);
        if (receipt.OrderId != id) throw new AppException(422, "Biên nhận thuộc đơn khác.");
        return await VerifyAsync(receipt, ct);
    }

    public async Task<PaymentOrderResponse> ReceiveAsync(byte[] body, string? timestamp, string? signature, CancellationToken ct)
    {
        EnsureSandbox();
        return await VerifyAsync(provider.Authenticate(body, timestamp, signature), ct);
    }

    private async Task<PaymentOrderResponse> VerifyAsync(VerifiedPayment receipt, CancellationToken ct)
    {
        await using var tx = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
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
            await db.PremiumPaymentOrders.AnyAsync(x => x.Provider == order.Provider && x.TransactionReference == receipt.TransactionReference, ct))
            throw new AppException(409, "Đơn đã đóng, hết hạn hoặc mã giao dịch đã được sử dụng.");
        if (!await db.Users.AnyAsync(x => x.Id == order.UserId && x.AccountState == "Active", ct))
            throw new AppException(409, "Tài khoản của đơn không có hiệu lực.");

        var entitlement = await db.PremiumEntitlements.SingleOrDefaultAsync(x => x.UserId == order.UserId, ct);
        var previous = entitlement?.Status.ToString() ?? "Free";
        if (entitlement is null)
        {
            entitlement = new() { Id = Guid.NewGuid(), UserId = order.UserId, CreatedAt = now };
            db.PremiumEntitlements.Add(entitlement);
        }
        var alreadyActive = entitlement.Revision > 0 && entitlement.Status == PremiumStatus.Active &&
            (entitlement.ExpiresAt is null || entitlement.ExpiresAt > now);
        if (!alreadyActive || entitlement.ExpiresAt.HasValue)
        {
            entitlement.Source = PremiumSource.SandboxBankTransfer;
            entitlement.Status = PremiumStatus.Active;
            entitlement.GrantedAt = now;
            entitlement.ExpiresAt = (alreadyActive ? entitlement.ExpiresAt!.Value : now).AddDays(order.EntitlementDays);
            entitlement.GrantedByAdminId = null;
            entitlement.RevokedByAdminId = null;
            entitlement.RevokedAt = null;
            entitlement.RevocationReason = null;
            entitlement.UpdatedAt = now;
            entitlement.Revision++;
        }
        order.State = PaymentOrderState.Paid;
        order.TransactionReference = receipt.TransactionReference;
        order.VerifiedAtUtc = now;
        db.AdminAuditEvents.Add(new() { Id = Guid.NewGuid(), TargetUserId = order.UserId,
            Action = "SandboxPaymentVerified", PreviousState = previous, NewState = entitlement.Source.ToString(),
            Reason = order.Id.ToString(), CreatedAt = now });
        await db.SaveChangesAsync(ct);
        await tx.CommitAsync(ct);
        return Map(order, now);
    }

    private async Task<PremiumPaymentOrder> Find(Guid user, Guid id, CancellationToken ct) =>
        await db.PremiumPaymentOrders.SingleOrDefaultAsync(x => x.UserId == user && x.Id == id && x.Provider == provider.Name, ct)
        ?? throw new AppException(404, "Không tìm thấy đơn.");

    private void EnsureSandbox()
    {
        if (!environment.IsDevelopment() || !options.Value.EnableDevelopmentSandbox || options.Value.SandboxPriceVnd <= 0)
            throw new AppException(503, "Thanh toán sandbox chưa được cấu hình.");
        var connection = new Npgsql.NpgsqlConnectionStringBuilder(db.Database.GetConnectionString());
        if (connection.Host is not ("localhost" or "127.0.0.1" or "::1") ||
            !(connection.Database?.StartsWith("coreup_demo_", StringComparison.Ordinal) == true ||
              connection.Database?.StartsWith("coreup_test_", StringComparison.Ordinal) == true))
            throw new AppException(503, "Thanh toán sandbox cần DB thử riêng trên localhost.");
    }

    private static PaymentOrderResponse Map(PremiumPaymentOrder order, DateTime now) =>
        new(order.Id, order.Provider, order.Product, order.Amount, order.Currency,
            order.State == PaymentOrderState.Pending && order.ExpiresAtUtc <= now ? "Expired" : order.State.ToString(),
            order.ExpiresAtUtc, order.CheckoutUrl, order.VerifiedAtUtc);
}
