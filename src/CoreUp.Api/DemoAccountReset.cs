using System.Data;
using System.Runtime.Versioning;
using System.Text;
using System.Text.Json;
using CoreUp.Domain;
using CoreUp.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Storage;
using Npgsql;

namespace CoreUp.Api;

internal static class DemoAccountReset
{
    private static readonly Guid[] Ids = [DemoAccountSetup.FreeId, DemoAccountSetup.PremiumId];
    private static readonly string[] Tables = ["user_profiles", "weight_records", "check_in_reminders", "weekly_check_ins",
        "workout_plans", "workout_plan_exercises", "training_proposals", "core_calendar_days", "survey_drafts"];

    public static async Task RunAsync(WebApplication app, CancellationToken ct)
    {
        if (!app.Environment.IsDevelopment() || OperatingSystem.IsWindows())
            throw new InvalidOperationException("Demo reset requires Development on a Unix host.");
        await using var scope = app.Services.CreateAsyncScope();
        var db = scope.ServiceProvider.GetRequiredService<CoreUpDbContext>();
        var target = new NpgsqlConnectionStringBuilder(db.Database.GetConnectionString());
        if (target.Host is not ("localhost" or "127.0.0.1" or "::1") || target.Database != DemoAccountSetup.Database)
            throw new InvalidOperationException("Demo reset requires the dedicated local demo database.");
        if ((await db.Database.GetPendingMigrationsAsync(ct)).Any())
            throw new InvalidOperationException("Apply reviewed migrations to the demo database before reset.");

        await using var tx = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
        // Maintenance uses the dedicated demo database only. Lock every source of the backup and FK checks before reading it.
        await db.Database.ExecuteSqlRawAsync("""
            LOCK TABLE users, premium_entitlements, user_profiles, weight_records, check_in_reminders, weekly_check_ins,
                workout_plans, workout_plan_exercises, training_proposals, core_calendar_days, survey_drafts, workout_sessions
            IN SHARE ROW EXCLUSIVE MODE NOWAIT
            """, ct);
        var users = await db.Users.AsNoTracking().Select(x => new
        {
            x.Id, x.Username, x.Role, x.AccountState, HasPassword = x.PasswordHash != null && x.PasswordHash != "",
            IsFixture = x.Email == x.Username + "@example.invalid"
        }).ToListAsync(ct);
        if (users.Count != 2 || users.Any(x => !x.IsFixture || !x.HasPassword || x.Role != ApplicationRole.User || x.AccountState != "Active") ||
            !users.Any(x => x.Id == Ids[0] && x.Username == DemoAccountSetup.FreeUsername) ||
            !users.Any(x => x.Id == Ids[1] && x.Username == DemoAccountSetup.PremiumUsername))
            throw new InvalidOperationException("Demo reset requires exactly the two known, active synthetic account IDs.");

        var now = app.Services.GetRequiredService<TimeProvider>().GetUtcNow().UtcDateTime;
        var grants = await db.PremiumEntitlements.AsNoTracking().ToListAsync(ct);
        if (grants.Count != 1 || grants[0].UserId != Ids[1] || grants[0].Status != PremiumStatus.Active ||
            grants[0].Source != PremiumSource.AdminDemoGrant || grants[0].ExpiresAt <= now)
            throw new InvalidOperationException("Expected tiers are Free and an active Premium demo grant.");
        if (await db.WorkoutSessions.AnyAsync(x => Ids.Contains(x.UserId), ct))
            throw new InvalidOperationException("Existing workouts require provenance review. Reset left all records untouched.");

        var snapshot = await SnapshotAsync(db, tx, ct);
        using var data = JsonDocument.Parse(snapshot);
        var counts = data.RootElement.EnumerateObject().ToDictionary(x => x.Name, x => x.Value.GetArrayLength());
        if (counts.Values.All(x => x == 0))
        {
            await tx.CommitAsync(ct);
            Console.WriteLine("Demo survey data is already empty. No records changed.");
            return;
        }
        var backup = await SaveBackupAsync(snapshot, now, ct);

        var plans = db.WorkoutPlans.Where(x => Ids.Contains(x.UserId));
        await db.SurveyDrafts.Where(x => Ids.Contains(x.UserId)).ExecuteDeleteAsync(ct);
        await db.CoreCalendarDays.Where(x => Ids.Contains(x.UserId)).ExecuteDeleteAsync(ct);
        await db.TrainingProposals.Where(x => Ids.Contains(x.UserId)).ExecuteDeleteAsync(ct);
        await db.WorkoutPlanExercises.Where(x => plans.Any(plan => plan.Id == x.WorkoutPlanId)).ExecuteDeleteAsync(ct);
        await plans.ExecuteDeleteAsync(ct);
        await db.WeeklyCheckIns.Where(x => Ids.Contains(x.UserId)).ExecuteDeleteAsync(ct);
        await db.CheckInReminders.Where(x => Ids.Contains(x.UserId)).ExecuteDeleteAsync(ct);
        await db.WeightRecords.Where(x => Ids.Contains(x.UserId)).ExecuteDeleteAsync(ct);
        await db.UserProfiles.Where(x => Ids.Contains(x.UserId)).ExecuteDeleteAsync(ct);
        await tx.CommitAsync(ct);
        Console.WriteLine($"Demo reset committed. Backup: {backup}");
        Console.WriteLine(string.Join(", ", counts.Select(x => $"{x.Key}={x.Value}")));
    }

    private static async Task<string> SnapshotAsync(CoreUpDbContext db, IDbContextTransaction transaction, CancellationToken ct)
    {
        var connection = (NpgsqlConnection)db.Database.GetDbConnection();
        await using var command = connection.CreateCommand();
        command.Transaction = (NpgsqlTransaction)transaction.GetDbTransaction();
        var queries = Tables.Select(table =>
        {
            var filter = table == "workout_plan_exercises"
                ? "item.\"WorkoutPlanId\" IN (SELECT \"Id\" FROM workout_plans WHERE \"UserId\"=ANY(@ids))"
                : "item.\"UserId\"=ANY(@ids)";
            return $"'{table}', COALESCE((SELECT jsonb_agg(to_jsonb(item)) FROM {table} AS item WHERE {filter}), '[]'::jsonb)";
        });
        command.CommandText = $"SELECT jsonb_build_object({string.Join(", ", queries)})::text";
        command.Parameters.AddWithValue("ids", Ids);
        return (string)(await command.ExecuteScalarAsync(ct))!;
    }

    [UnsupportedOSPlatform("windows")]
    private static async Task<string> SaveBackupAsync(string json, DateTime now, CancellationToken ct)
    {
        var directory = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".config", "core-up", "backups");
        Directory.CreateDirectory(directory, UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute);
        var path = Path.Combine(directory, $"demo-survey-{now:yyyyMMdd-HHmmss}-{Guid.NewGuid():N}.json");
        await using var file = new FileStream(path, new FileStreamOptions
        {
            Mode = FileMode.CreateNew, Access = FileAccess.Write, Share = FileShare.None,
            UnixCreateMode = UnixFileMode.UserRead | UnixFileMode.UserWrite
        });
        await file.WriteAsync(Encoding.UTF8.GetBytes(json), ct);
        file.Flush(flushToDisk: true);
        return path;
    }
}
