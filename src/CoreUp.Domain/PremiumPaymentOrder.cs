namespace CoreUp.Domain;

public enum PaymentOrderState { Pending, Paid, Cancelled, NeedsReview }

public sealed class PremiumPaymentOrder
{
    public Guid Id { get; set; }
    public Guid UserId { get; set; }
    public string Provider { get; set; } = "";
    public string Product { get; set; } = "";
    public long Amount { get; set; }
    public string Currency { get; set; } = "VND";
    public int EntitlementDays { get; set; }
    public DateTime CreatedAtUtc { get; set; }
    public DateTime ExpiresAtUtc { get; set; }
    public PaymentOrderState State { get; set; }
    public string? ProviderOrderReference { get; set; }
    public string? CheckoutUrl { get; set; }
    public string? ReceivingAccount { get; set; }
    public string? ReceivingName { get; set; }
    public string? TransactionReference { get; set; }
    public DateTime? VerifiedAtUtc { get; set; }
}
