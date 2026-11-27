namespace CoreUp.Domain;

public sealed class RefreshSession
{
    public Guid Id { get; set; }
    public Guid UserId { get; set; }
    public string TokenHash { get; set; } = string.Empty;
    public int TokenVersion { get; set; }
    public DateTime ExpiresAtUtc { get; set; }
    public User User { get; set; } = null!;
}
