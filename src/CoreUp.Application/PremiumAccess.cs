using CoreUp.Domain;
using Microsoft.EntityFrameworkCore;

namespace CoreUp.Application;

public static class PremiumAccess
{
    public static async Task<PremiumEntitlement> RequireAsync(IApplicationDbContext db, Guid userId,
        DateTime nowUtc, CancellationToken ct)
    {
        if (!await db.Users.AnyAsync(x => x.Id == userId && x.AccountState == "Active", ct))
            throw new AppException(403, "Tài khoản đã bị hạn chế.");
        var entitlement = await db.PremiumEntitlements.AsNoTracking()
            .SingleOrDefaultAsync(x => x.UserId == userId, ct);
        if (entitlement is null || entitlement.Status != PremiumStatus.Active || entitlement.ExpiresAt <= nowUtc)
            throw new AppException(403, "Tính năng cần quyền Premium đang có hiệu lực.");
        return entitlement;
    }
}
