using System.Data;
using System.Runtime.Versioning;
using System.Security.Cryptography;
using System.Text.Json;
using CoreUp.Application;
using CoreUp.Domain;
using CoreUp.Infrastructure.Persistence;
using CoreUp.Infrastructure.Premium;
using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;
using Npgsql;

namespace CoreUp.Api;

internal static class DemoAccountSetup
{
    private const string Database = "coreup_demo_20261126";
    private static readonly Guid FreeId = new("6d1d1a09-8808-47c2-a35a-8b9e631794a1");
    private static readonly Guid PremiumId = new("6d1d1a09-8808-47c2-a35a-8b9e631794a2");
    private const string FreeUsername = "coreup_demo_free";
    private const string PremiumUsername = "coreup_demo_premium";
    private const string TimeZone = "Asia/Ho_Chi_Minh";
    private const UnixFileMode PrivateFile = UnixFileMode.UserRead | UnixFileMode.UserWrite;
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web) { WriteIndented = true };

    public static async Task RunAsync(WebApplication app, CancellationToken ct)
    {
        if (!app.Environment.IsDevelopment() || OperatingSystem.IsWindows())
            throw new InvalidOperationException("Demo setup requires Development on a Unix host.");
        await using var scope = app.Services.CreateAsyncScope();
        var services = scope.ServiceProvider;
        var db = services.GetRequiredService<CoreUpDbContext>();
        var settings = new NpgsqlConnectionStringBuilder(db.Database.GetConnectionString());
        if (settings.Host is not ("localhost" or "127.0.0.1" or "::1") || settings.Database != Database)
            throw new InvalidOperationException($"Demo setup requires the dedicated local database {Database}.");
        if ((await db.Database.GetPendingMigrationsAsync(ct)).Any())
            throw new InvalidOperationException("Apply the reviewed migrations before demo setup.");

        await using var tx = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
        var users = await db.Users.AsNoTracking().ToListAsync(ct);
        if (users.Count == 2 && users.Any(x => x.Id == FreeId && x.Username == FreeUsername) &&
            users.Any(x => x.Id == PremiumId && x.Username == PremiumUsername))
        {
            Console.WriteLine("Demo fixture already exists. No account was updated.");
            return;
        }
        if (users.Count != 0)
            throw new InvalidOperationException("Demo fixture requires an empty dedicated database on first run.");

        var path = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".config", "core-up", "demo-20261126.json");
        var credentials = await ReadOrCreateCredentials(path, ct);
        var clock = services.GetRequiredService<TimeProvider>();
        var now = clock.GetUtcNow().UtcDateTime;
        var hasher = services.GetRequiredService<IPasswordHasher<User>>();
        foreach (var (id, credential) in new[] { (FreeId, credentials.Free), (PremiumId, credentials.Premium) })
        {
            var user = new User { Id = id, Username = credential.Username, Email = credential.Username + "@example.invalid",
                EmailVerified = true, CreatedAt = now };
            user.PasswordHash = hasher.HashPassword(user, credential.Password);
            db.Users.Add(user);
        }
        db.PremiumEntitlements.Add(new() { Id = Guid.NewGuid(), UserId = PremiumId, Status = PremiumStatus.Active,
            Source = PremiumSource.AdminDemoGrant, GrantedAt = now, CreatedAt = now, UpdatedAt = now, Revision = 1 });
        db.AdminAuditEvents.Add(new() { Id = Guid.NewGuid(), TargetUserId = PremiumId, Action = "PremiumGranted",
            PreviousState = "Free", NewState = "AdminDemoGrant", Reason = "DevelopmentFixture", CreatedAt = now });
        await db.SaveChangesAsync(ct);
        var profiles = services.GetRequiredService<ProfileService>();
        await profiles.AssessAsync(FreeId, new()
        {
            FullName = "Demo Free", UserSelectedLevel = FitnessLevel.Beginner, Answers = [0, 1, 1, 0, 1, 0, 0],
            ShareMeasurements = true, HeightCm = 168, WeightKg = 65
        }, ct);
        await profiles.AssessAsync(PremiumId, new()
        {
            FullName = "Demo Premium", UserSelectedLevel = FitnessLevel.Intermediate, Answers = [1, 1, 1, 1, 1, 1, 0],
            ShareMeasurements = true, HeightCm = 172, WeightKg = 70
        }, ct);
        var fixtureProfiles = await db.UserProfiles.ToListAsync(ct);
        foreach (var profile in fixtureProfiles)
        {
            profile.DateOfBirth = profile.UserId == FreeId ? new(1998, 4, 14) : new(1994, 8, 22);
            profile.Goal = profile.UserId == FreeId ? FitnessGoal.BuildMuscle : FitnessGoal.Maintain;
        }
        await db.SaveChangesAsync(ct);
        await services.GetRequiredService<WeeklyCheckInService>().CreateAsync(PremiumId, new()
        {
            TimeZoneId = TimeZone, ConsentVersion = WeeklyCheckInService.ConsentVersion, HeightCm = 172, WeightKg = 70, WaistCm = 81,
            SleepQuality = 4, Fatigue = 2, Rpe = 5, Recovery = RecoveryRating.Recovered, PainOrLimitation = false,
            AvailableWeekdays = [DayOfWeek.Monday, DayOfWeek.Wednesday, DayOfWeek.Friday]
        }, ct);
        var training = services.GetRequiredService<TrainingRecommendationService>();
        var proposal = await training.CreateAsync(PremiumId, new()
        {
            TimeZoneId = TimeZone, ConsentVersion = TrainingRecommendationService.ConsentVersion,
            PreferredMinutes = 25
        }, ct);
        // The demo fixture explicitly accepts its own synthetic proposal; normal accounts always decide through the API.
        await training.DecideAsync(PremiumId, proposal.Id ?? throw new InvalidOperationException("Demo proposal was unavailable."),
            ProposalDecision.Accept, ct);
        await tx.CommitAsync(ct);
        Console.WriteLine($"Created two Development demo accounts. Private credential file: {path}");
    }

    [UnsupportedOSPlatform("windows")]
    private static async Task<DemoCredentials> ReadOrCreateCredentials(string path, CancellationToken ct)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!, PrivateFile | UnixFileMode.UserExecute);
        if (!File.Exists(path))
        {
            var generated = new DemoCredentials(
                new(FreeUsername, Convert.ToHexString(RandomNumberGenerator.GetBytes(24)) + "!a"),
                new(PremiumUsername, Convert.ToHexString(RandomNumberGenerator.GetBytes(24)) + "!a"));
            await using var stream = new FileStream(path, new FileStreamOptions
            {
                Mode = FileMode.CreateNew, Access = FileAccess.Write, Share = FileShare.None, UnixCreateMode = PrivateFile
            });
            await JsonSerializer.SerializeAsync(stream, generated, Json, ct);
            return generated;
        }
        if (new FileInfo(path).LinkTarget is not null || File.GetUnixFileMode(path) != PrivateFile)
            throw new InvalidOperationException("The demo credentials must be a private regular file (0600).");
        await using var input = File.OpenRead(path);
        var existing = await JsonSerializer.DeserializeAsync<DemoCredentials>(input, Json, ct);
        if (existing is null || existing.Free?.Username != FreeUsername || existing.Premium?.Username != PremiumUsername ||
            existing.Free.Password.Length < 32 || existing.Premium.Password.Length < 32 ||
            existing.Free.Password == existing.Premium.Password)
            throw new InvalidOperationException("The existing demo credential file is invalid.");
        return existing;
    }

    private sealed record Credential(string Username, string Password);
    private sealed record DemoCredentials(Credential Free, Credential Premium);
}
