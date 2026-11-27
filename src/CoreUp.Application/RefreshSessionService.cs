using System.Security.Cryptography;
using System.Text;
using CoreUp.Domain;
using Microsoft.EntityFrameworkCore;

namespace CoreUp.Application;

public sealed class RefreshSessionService(IApplicationDbContext db, IJwtTokenService jwt, TimeProvider clock)
{
    public async Task<AuthResponse> IssueAsync(User user, CancellationToken ct)
    {
        var refresh = Generate();
        var response = CreateResponse(user, refresh);
        db.RefreshSessions.Add(new RefreshSession
        {
            Id = Guid.NewGuid(), UserId = user.Id, TokenVersion = user.TokenVersion,
            TokenHash = Hash(refresh), ExpiresAtUtc = clock.GetUtcNow().UtcDateTime.AddDays(30)
        });
        await db.SaveChangesAsync(ct);
        return response;
    }

    public async Task<AuthResponse> RotateAsync(string token, CancellationToken ct)
    {
        var session = await db.RefreshSessions.Include(x => x.User).ThenInclude(x => x.Profile)
            .SingleOrDefaultAsync(x => x.TokenHash == Hash(token), ct);
        if (session is null || session.ExpiresAtUtc <= clock.GetUtcNow().UtcDateTime ||
            session.TokenVersion != session.User.TokenVersion || session.User.AccountState != "Active")
            throw InvalidSession();

        var refresh = Generate();
        var response = CreateResponse(session.User, refresh);
        session.TokenHash = Hash(refresh);
        try { await db.SaveChangesAsync(ct); }
        catch (DbUpdateConcurrencyException) { throw InvalidSession(); }
        return response;
    }

    public async Task RevokeAsync(string token, CancellationToken ct) =>
        await db.RefreshSessions.Where(x => x.TokenHash == Hash(token)).ExecuteDeleteAsync(ct);

    private AuthResponse CreateResponse(User user, string refresh) =>
        new(user.Id, user.Email, jwt.Create(user), user.Profile is null,
            user.VerificationRequired && !user.EmailVerified, user.VerificationRequired, refresh);

    private static string Generate() => Convert.ToHexString(RandomNumberGenerator.GetBytes(32));
    private static string Hash(string token) => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(token)));
    private static AppException InvalidSession() => new(401, "Phiên đăng nhập không còn hợp lệ. Vui lòng đăng nhập lại.");
}
