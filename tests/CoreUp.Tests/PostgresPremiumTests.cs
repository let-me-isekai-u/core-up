using System.Globalization;
using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using CoreUp.Application;
using CoreUp.Domain;
using CoreUp.Infrastructure.Authentication;
using CoreUp.Infrastructure.Persistence;
using CoreUp.Infrastructure.Premium;
using Google.Apis.Auth;
using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection.Extensions;

namespace CoreUp.Tests;

public sealed partial class PostgresCoreCatalogTests
{
    private const string SandboxKey = "generated-provider-fixture-key-for-test-only";
    private const string Zone = "Asia/Ho_Chi_Minh";

    [PostgresFact]
    public async Task Premium_ConsentProposalScheduleSafetyPersistenceAndAuthorization()
    {
        await using var baseFactory = Factory();
        var clock = new MutableClock(new(2026, 11, 29, 16, 59, 0, TimeSpan.Zero));
        await using var factory = baseFactory.WithWebHostBuilder(builder => builder.ConfigureServices(services =>
        {
            services.RemoveAll<TimeProvider>();
            services.AddSingleton<TimeProvider>(clock);
        }));
        using var client = factory.CreateClient();
        using var scope = factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<CoreUpDbContext>();
        await db.Database.MigrateAsync();
        const string calendar = "/api/premium/calendar?period=Week&timeZoneId=" + Zone;
        const string proposals = "/api/premium/training/proposals";
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync(calendar)).StatusCode);
        var user = await SignInFixture(client, scope.ServiceProvider, db);
        Assert.Equal(HttpStatusCode.Forbidden, (await client.GetAsync(calendar)).StatusCode);
        var entitlement = new PremiumEntitlement { Id = Guid.NewGuid(), UserId = user.Id, GrantedAt = clock.GetUtcNow().UtcDateTime,
            CreatedAt = clock.GetUtcNow().UtcDateTime, UpdatedAt = clock.GetUtcNow().UtcDateTime, Revision = 1 };
        db.PremiumEntitlements.Add(entitlement);
        await db.SaveChangesAsync();
        Assert.Equal(HttpStatusCode.OK, (await client.PostAsJsonAsync("/api/profile/fitness-assessment", Assessment("Beginner"))).StatusCode);
        var input = new { timeZoneId = Zone, consentVersion = TrainingRecommendationService.ConsentVersion, preferredMinutes = 20,
            availableWeekdays = new[] { "Monday", "Wednesday", "Friday" } };
        Assert.Equal("2026-11-23", (await Json(await client.GetAsync(calendar))).GetProperty("from").GetString());
        Assert.Equal("InsufficientData", (await Json(await client.PostAsJsonAsync(proposals, input))).GetProperty("status").GetString());
        clock.Advance(TimeSpan.FromMinutes(2)); // Monday in Viet Nam, Sunday in UTC.
        var empty = await Json(await client.GetAsync(calendar));
        Assert.Equal("2026-11-30", empty.GetProperty("from").GetString());
        const string checkIns = "/api/premium/check-ins";
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostAsJsonAsync(checkIns, new { timeZoneId = Zone, waistCm = 85 })).StatusCode);
        const string reminder = checkIns + "/reminder";
        Assert.False((await Json(await client.GetAsync(reminder))).GetProperty("enabled").GetBoolean());
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PutAsJsonAsync(reminder, new { enabled = true })).StatusCode);
        var enabled = await Json(await client.PutAsJsonAsync(reminder,
            new { enabled = true, dayOfWeek = "Monday", localTime = "19:30:00", timeZoneId = Zone }));
        Assert.True(enabled.GetProperty("enabled").GetBoolean());
        Assert.Equal("19:30:00", (await Json(await client.GetAsync(reminder))).GetProperty("localTime").GetString());
        var disabled = await Json(await client.PutAsJsonAsync(reminder, new { enabled = false }));
        Assert.Equal(JsonValueKind.Null, disabled.GetProperty("localTime").ValueKind);
        var checkIn = new { timeZoneId = Zone, consentVersion = WeeklyCheckInService.ConsentVersion,
            waistCm = 85, recovery = "Recovered", painOrLimitation = false, rpe = 4 };
        Assert.Equal(HttpStatusCode.Created, (await client.PostAsJsonAsync(checkIns, checkIn)).StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, (await client.PostAsJsonAsync(checkIns, checkIn)).StatusCode);
        var proposal = await Json(await client.PostAsJsonAsync(proposals, input));
        var stale = await Json(await client.PostAsJsonAsync(proposals, input));
        var id = proposal.GetProperty("id").GetGuid();
        var decide = $"{proposals}/{id}/decision";
        Assert.Equal("Pending", proposal.GetProperty("state").GetString());
        Assert.All(proposal.GetProperty("preview").GetProperty("exercises").EnumerateArray(), x =>
            Assert.NotEqual("hollow-body-hold", x.GetProperty("slug").GetString()));
        Assert.Equal(0, (await Json(await client.GetAsync(calendar))).GetProperty("planned").GetInt32());
        Assert.Equal("Deferred", (await Json(await client.PostAsJsonAsync(decide, new { decision = "Defer" }))).GetProperty("state").GetString());
        var accepted = await Json(await client.PostAsJsonAsync(decide, new { decision = "Accept" }));
        Assert.Equal("Accepted", accepted.GetProperty("state").GetString());
        var plan = accepted.GetProperty("workoutPlanId").GetGuid();
        Assert.Equal(plan, (await Json(await client.PostAsJsonAsync(decide, new { decision = "Accept" }))).GetProperty("workoutPlanId").GetGuid());
        Assert.Equal(HttpStatusCode.Conflict, (await client.PostAsJsonAsync($"{proposals}/{stale.GetProperty("id").GetGuid()}/decision",
            new { decision = "Accept" })).StatusCode);
        var rejected = await Json(await client.PostAsJsonAsync(proposals, input));
        Assert.Equal("Rejected", (await Json(await client.PostAsJsonAsync(
            $"{proposals}/{rejected.GetProperty("id").GetGuid()}/decision", new { decision = "Reject" }))).GetProperty("state").GetString());

        var week = await Json(await client.GetAsync(calendar));
        var workout = week.GetProperty("days").EnumerateArray().First(x => x.GetProperty("status").GetString() == "Workout");
        var dayId = workout.GetProperty("scheduleDayId").GetGuid();
        var fromDate = workout.GetProperty("localDate").GetString();
        var target = week.GetProperty("days").EnumerateArray().First(x => x.GetProperty("status").GetString() == "Rest");
        var toDate = target.GetProperty("localDate").GetString();
        Assert.Equal(HttpStatusCode.NoContent, (await client.PostAsJsonAsync($"/api/premium/calendar/days/{dayId}/reschedule",
            new { localDate = toDate })).StatusCode);
        week = await Json(await client.GetAsync(calendar));
        Assert.Contains(week.GetProperty("days").EnumerateArray(), x => x.GetProperty("localDate").GetString() == fromDate &&
            x.GetProperty("status").GetString() == "Rescheduled");
        var month = await Json(await client.GetAsync("/api/premium/calendar?period=Month&date=2026-12-01&timeZoneId=America/Los_Angeles"));
        Assert.Equal(31, month.GetProperty("days").GetArrayLength());
        Assert.Contains(month.GetProperty("days").EnumerateArray(), x => x.GetProperty("timeZoneId").GetString() == Zone);
        var actualDayId = target.GetProperty("scheduleDayId").GetGuid();
        Assert.Equal(HttpStatusCode.Conflict, (await client.PostAsJsonAsync("/api/workout-sessions/start",
            new { workoutPlanId = plan, scheduleDayId = actualDayId })).StatusCode);
        var dayOffset = DateOnly.Parse(toDate!, CultureInfo.InvariantCulture).DayNumber - new DateOnly(2026, 11, 30).DayNumber;
        clock.Advance(TimeSpan.FromDays(dayOffset));
        var session = await Json(await client.PostAsJsonAsync("/api/workout-sessions/start",
            new { workoutPlanId = plan, scheduleDayId = actualDayId }));
        var sessionId = session.GetProperty("id").GetGuid();
        foreach (var row in session.GetProperty("exercises").EnumerateArray())
        {
            var sets = row.GetProperty("targetSets").GetInt32();
            var reps = row.GetProperty("targetReps");
            var duration = row.GetProperty("targetDurationSeconds");
            Assert.Equal(HttpStatusCode.OK, (await client.PutAsJsonAsync(
                $"/api/workout-sessions/{sessionId}/exercises/{row.GetProperty("id").GetGuid()}",
                new { completedSets = sets, completedReps = reps.ValueKind == JsonValueKind.Null ? 0 : reps.GetInt32() * sets,
                    completedDurationSeconds = duration.ValueKind == JsonValueKind.Null ? 0 : duration.GetInt32() * sets,
                    isCompleted = true })).StatusCode);
        }
        clock.Advance(TimeSpan.FromMinutes(15));
        Assert.Equal(HttpStatusCode.OK, (await client.PostAsync($"/api/workout-sessions/{sessionId}/complete", null)).StatusCode);
        clock.Advance(TimeSpan.FromDays(2)); // A recovery day must preserve the scheduled streak.
        Assert.Equal(1, (await Json(await client.GetAsync(calendar))).GetProperty("scheduledSessionStreak").GetInt32());
        Assert.True(CoreLocalCalendar.ViolatesRollingRest(Enumerable.Range(0, 7).Select(x => new DateOnly(2026, 12, 27).AddDays(x))));

        clock.Advance(TimeSpan.FromDays(7));
        Assert.Equal(HttpStatusCode.Created, (await client.PostAsJsonAsync(checkIns, new { timeZoneId = Zone,
            consentVersion = WeeklyCheckInService.ConsentVersion, recovery = "Partial", painOrLimitation = true })).StatusCode);
        Assert.Equal("NeedsReview", (await Json(await client.PostAsJsonAsync(proposals, input))).GetProperty("status").GetString());

        const string nutrition = "/api/premium/nutrition/guidance";
        Assert.Equal("InsufficientData", (await Json(await client.PostAsJsonAsync(nutrition, new { timeZoneId = Zone }))).GetProperty("status").GetString());
        Assert.Equal("NeedsProfessionalReview", (await Json(await client.PostAsJsonAsync(nutrition,
            new { timeZoneId = Zone, consentVersion = NutritionGuidanceService.ConsentVersion,
                screening = "HasListedFlags", ageYears = 30 }))).GetProperty("status").GetString());
        Assert.Equal("NeedsProfessionalReview", (await Json(await client.PostAsJsonAsync(nutrition,
            new { timeZoneId = Zone, consentVersion = NutritionGuidanceService.ConsentVersion,
                screening = "NoListedFlags", ageYears = 18 }))).GetProperty("status").GetString());
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostAsJsonAsync(nutrition,
            new { timeZoneId = Zone, consentVersion = NutritionGuidanceService.ConsentVersion, heightCm = 1.72 })).StatusCode);
        var general = await Json(await client.PostAsJsonAsync(nutrition, new { timeZoneId = Zone,
            consentVersion = NutritionGuidanceService.ConsentVersion, screening = "NoListedFlags",
            ageYears = 30 }));
        Assert.Equal(JsonValueKind.Null, general.GetProperty("reeEstimateKcalPerDay").ValueKind);
        var guidance = await Json(await client.PostAsJsonAsync(nutrition, new { timeZoneId = Zone,
            consentVersion = NutritionGuidanceService.ConsentVersion, screening = "NoListedFlags",
            ageYears = 30, heightCm = 170, weightKg = 70, equationBranch = "MaleCoefficient" }));
        Assert.Equal("NeedsReviewedPolicy", guidance.GetProperty("status").GetString());
        Assert.Equal(1617.5m, guidance.GetProperty("reeEstimateKcalPerDay").GetDecimal());
        Assert.Equal(JsonValueKind.Null, guidance.GetProperty("tdeeEstimateKcalPerDay").ValueKind);
        Assert.Equal(JsonValueKind.Null, guidance.GetProperty("energyTargetKcalPerDay").ValueKind);

        entitlement.ExpiresAt = entitlement.GrantedAt.AddDays(1);
        await db.SaveChangesAsync();
        Assert.Equal(HttpStatusCode.Forbidden, (await client.GetAsync(calendar)).StatusCode);
        entitlement.Status = PremiumStatus.Revoked;
        entitlement.RevokedAt = clock.GetUtcNow().UtcDateTime;
        entitlement.RevocationReason = "Fixture";
        await db.SaveChangesAsync();
        Assert.Equal(HttpStatusCode.Forbidden, (await client.GetAsync(calendar)).StatusCode);
        user.AccountState = "Disabled";
        await db.SaveChangesAsync();
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync(calendar)).StatusCode);
    }

    [PostgresFact]
    public async Task SandboxPayment_RequiresVerifiedMatchingReceiptAndGrantsOnce()
    {
        await using var baseFactory = Factory();
        await using var factory = baseFactory.WithWebHostBuilder(builder => builder.ConfigureServices(services =>
            services.Configure<PremiumPaymentOptions>(x =>
            {
                x.EnableDevelopmentSandbox = true;
                x.SandboxPriceVnd = 99000;
                x.SandboxWebhookKey = SandboxKey;
            })));
        using var client = factory.CreateClient();
        using var other = factory.CreateClient();
        using var callback = factory.CreateClient();
        using var scope = factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<CoreUpDbContext>();
        await db.Database.MigrateAsync();
        var user = await SignInFixture(client, scope.ServiceProvider, db);
        await SignInFixture(other, scope.ServiceProvider, db);
        const string orders = "/api/premium/payments/orders";
        var order = await Json(await client.PostAsync(orders, null));
        var id = order.GetProperty("id").GetGuid();
        Assert.Equal("Pending", order.GetProperty("status").GetString());
        Assert.Equal(HttpStatusCode.NotFound, (await other.GetAsync($"{orders}/{id}")).StatusCode);
        Assert.False((await Json(await client.GetAsync("/api/account/entitlement"))).GetProperty("hasPremium").GetBoolean());
        var payment = new VerifiedPayment(id, id.ToString("N"), Guid.NewGuid().ToString("N"), "Paid", 99000, "VND", DateTimeOffset.UtcNow);
        Assert.Equal(HttpStatusCode.Unauthorized, await Send(payment, "wrong"));
        Assert.Equal(HttpStatusCode.UnprocessableEntity, await Send(payment with { Amount = 1 }));
        Assert.Equal(HttpStatusCode.UnprocessableEntity, await Send(payment with { Currency = "USD" }));
        Assert.Equal(HttpStatusCode.UnprocessableEntity, await Send(payment with { ProviderOrderReference = "wrong" }));
        Assert.Equal(HttpStatusCode.NotFound, await Send(payment with { OrderId = Guid.NewGuid() }));
        Assert.Equal(HttpStatusCode.OK, await Send(payment));
        Assert.Equal(HttpStatusCode.OK, await Send(payment));
        Assert.True((await Json(await client.GetAsync("/api/account/entitlement"))).GetProperty("hasPremium").GetBoolean());
        Assert.False((await Json(await other.GetAsync("/api/account/entitlement"))).GetProperty("hasPremium").GetBoolean());
        Assert.Equal(1, await db.AdminAuditEvents.CountAsync(x => x.TargetUserId == user.Id && x.Action == "SandboxPaymentVerified"));
        var next = (await Json(await other.PostAsync(orders, null))).GetProperty("id").GetGuid();
        Assert.Equal(HttpStatusCode.Conflict, await Send(payment with { OrderId = next, ProviderOrderReference = next.ToString("N"),
            PaidAtUtc = DateTimeOffset.UtcNow }));
        Assert.Equal("Cancelled", (await Json(await other.PostAsync($"{orders}/{next}/cancel", null))).GetProperty("status").GetString());
        Assert.Equal(HttpStatusCode.Conflict, await Send(payment with { OrderId = next, ProviderOrderReference = next.ToString("N"),
            TransactionReference = Guid.NewGuid().ToString("N"), PaidAtUtc = DateTimeOffset.UtcNow }));

        async Task<HttpStatusCode> Send(VerifiedPayment receipt, string? forcedSignature = null)
        {
            var payload = JsonSerializer.Serialize(receipt, new JsonSerializerOptions(JsonSerializerDefaults.Web));
            var time = DateTimeOffset.UtcNow.ToUnixTimeSeconds().ToString(CultureInfo.InvariantCulture);
            var signature = forcedSignature ?? Convert.ToHexString(HMACSHA256.HashData(Encoding.UTF8.GetBytes(SandboxKey),
                Encoding.UTF8.GetBytes(time + "." + payload)));
            using var request = new HttpRequestMessage(HttpMethod.Post, "/api/premium/payments/sandbox/webhook")
            {
                Content = new StringContent(payload, Encoding.UTF8, "application/json")
            };
            request.Headers.Add("X-CoreUp-Timestamp", time);
            request.Headers.Add("X-CoreUp-Signature", signature);
            return (await callback.SendAsync(request)).StatusCode;
        }
    }

    [PostgresFact]
    public async Task SandboxPayment_ReconcilesSignedReceiptAndRejectsExpiredOrder()
    {
        var receiptDirectory = Directory.CreateTempSubdirectory("coreup-reconcile-");
        try
        {
            var clock = new MutableClock(DateTimeOffset.UtcNow);
            await using var baseFactory = Factory();
            await using var factory = baseFactory.WithWebHostBuilder(builder => builder.ConfigureServices(services =>
            {
                services.RemoveAll<TimeProvider>();
                services.AddSingleton<TimeProvider>(clock);
                services.Configure<PremiumPaymentOptions>(x =>
                {
                    x.EnableDevelopmentSandbox = true;
                    x.SandboxPriceVnd = 49000;
                    x.SandboxWebhookKey = SandboxKey;
                    x.SandboxReceiptDirectory = receiptDirectory.FullName;
                });
            }));
            using var authenticated = factory.CreateClient();
            using var scope = factory.Services.CreateScope();
            var db = scope.ServiceProvider.GetRequiredService<CoreUpDbContext>();
            await db.Database.MigrateAsync();
            await SignInFixture(authenticated, scope.ServiceProvider, db);
            const string orders = "/api/premium/payments/orders";
            var old = (await Json(await authenticated.PostAsync(orders, null))).GetProperty("id").GetGuid();
            var oldPaidAt = clock.GetUtcNow();
            clock.Advance(TimeSpan.FromMinutes(31));
            await WriteReceipt(old, oldPaidAt);
            Assert.Equal(HttpStatusCode.Conflict,
                (await authenticated.PostAsync($"{orders}/{old}/reconcile", null)).StatusCode);
            Assert.False((await Json(await authenticated.GetAsync("/api/account/entitlement"))).GetProperty("hasPremium").GetBoolean());

            var fresh = (await Json(await authenticated.PostAsync(orders, null))).GetProperty("id").GetGuid();
            Assert.Equal("Pending", (await Json(await authenticated.PostAsync($"{orders}/{fresh}/reconcile", null))).GetProperty("status").GetString());
            await WriteReceipt(fresh, clock.GetUtcNow());
            Assert.Equal("Paid", (await Json(await authenticated.PostAsync($"{orders}/{fresh}/reconcile", null))).GetProperty("status").GetString());
            Assert.True((await Json(await authenticated.GetAsync("/api/account/entitlement"))).GetProperty("hasPremium").GetBoolean());

            Task WriteReceipt(Guid id, DateTimeOffset paidAt)
            {
                var body = JsonSerializer.SerializeToUtf8Bytes(new VerifiedPayment(id, id.ToString("N"), Guid.NewGuid().ToString("N"),
                    "Paid", 49000, "VND", paidAt), new JsonSerializerOptions(JsonSerializerDefaults.Web));
                var timestamp = clock.GetUtcNow().ToUnixTimeSeconds().ToString(CultureInfo.InvariantCulture);
                var message = Encoding.UTF8.GetBytes(timestamp + ".").Concat(body).ToArray();
                var signature = Convert.ToHexString(HMACSHA256.HashData(Encoding.UTF8.GetBytes(SandboxKey), message));
                var envelope = JsonSerializer.Serialize(new { bodyBase64 = Convert.ToBase64String(body), timestamp, signature });
                return File.WriteAllTextAsync(Path.Combine(receiptDirectory.FullName, $"{id:N}.json"), envelope);
            }
        }
        finally
        {
            receiptDirectory.Delete(recursive: true);
        }
    }

    [Fact]
    public async Task GoogleTokenVerifier_RejectsInvalidTokenWithoutAcceptingClaims()
    {
        var config = new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string, string?>
        {
            ["Google:ClientIds:0"] = "fixture-only"
        }).Build();
        var error = await Assert.ThrowsAsync<AppException>(() => new GoogleTokenVerifier(config).VerifyAsync("invalid"));
        Assert.Equal(401, error.StatusCode);
    }

    [PostgresFact]
    public async Task Google_ConfigurationCollisionExplicitLinkAndDisabledAccount()
    {
        await using var baseFactory = Factory();
        await using var noAudiences = baseFactory.WithWebHostBuilder(builder =>
            builder.ConfigureAppConfiguration((_, config) =>
                config.AddInMemoryCollection(new Dictionary<string, string?> { ["Google:ClientIds:0"] = "" })));
        using var unconfigured = noAudiences.CreateClient();
        Assert.Equal(HttpStatusCode.ServiceUnavailable, (await unconfigured.PostAsJsonAsync("/api/auth/google",
            new { idToken = "invalid" })).StatusCode);
        var verifier = new VerifiedGoogleFixture();
        await using var factory = baseFactory.WithWebHostBuilder(builder => builder.ConfigureServices(services =>
        {
            services.RemoveAll<IGoogleTokenVerifier>();
            services.AddSingleton<IGoogleTokenVerifier>(verifier);
        }));
        using var client = factory.CreateClient();
        using var scope = factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<CoreUpDbContext>();
        await db.Database.MigrateAsync();
        const string password = "test-only-C0re-Password!";
        var user = await SignInFixture(client, scope.ServiceProvider, db, password);
        verifier.Payload = new() { Subject = Guid.NewGuid().ToString("N"), Email = user.Email, EmailVerified = true };
        Assert.Equal(HttpStatusCode.Conflict, (await client.PostAsJsonAsync("/api/auth/google", new { idToken = "fixture" })).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await client.PostAsJsonAsync("/api/auth/google/link", new { idToken = "fixture",
            currentPassword = password })).StatusCode);
        var signedIn = await Json(await client.PostAsJsonAsync("/api/auth/google", new { idToken = "fixture" }));
        Assert.Equal(user.Id, signedIn.GetProperty("userId").GetGuid());
        Grant(db, user);
        await db.SaveChangesAsync();
        var firstRefresh = signedIn.GetProperty("refreshToken").GetString();
        var rotated = await Json(await client.PostAsJsonAsync("/api/auth/refresh", new { refreshToken = firstRefresh }));
        Assert.Equal(user.Id, rotated.GetProperty("userId").GetGuid());
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.PostAsJsonAsync("/api/auth/refresh",
            new { refreshToken = firstRefresh })).StatusCode);
        var nextRefresh = rotated.GetProperty("refreshToken").GetString();
        Assert.NotEqual(firstRefresh, nextRefresh);
        client.DefaultRequestHeaders.Authorization = new("Bearer", rotated.GetProperty("accessToken").GetString());
        Assert.True((await Json(await client.GetAsync("/api/account/entitlement"))).GetProperty("hasPremium").GetBoolean());
        Assert.Equal(HttpStatusCode.NoContent, (await client.PostAsJsonAsync("/api/auth/logout",
            new { refreshToken = nextRefresh })).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.PostAsJsonAsync("/api/auth/refresh",
            new { refreshToken = nextRefresh })).StatusCode);

        var googleEmail = $"{Guid.NewGuid():N}@gmail.com";
        verifier.Payload = new() { Subject = Guid.NewGuid().ToString("N"), Email = googleEmail, EmailVerified = true };
        var googleAccount = await Json(await client.PostAsJsonAsync("/api/auth/google", new { idToken = "fixture" }));
        var googleAgain = await Json(await client.PostAsJsonAsync("/api/auth/google", new { idToken = "fixture" }));
        Assert.Equal(googleAccount.GetProperty("userId").GetGuid(), googleAgain.GetProperty("userId").GetGuid());
        var reset = await Json(await client.PostAsJsonAsync("/api/auth/forgot-password", new { email = googleEmail }));
        var unknown = await Json(await client.PostAsJsonAsync("/api/auth/forgot-password", new { email = "missing@example.invalid" }));
        Assert.Equal(unknown.GetRawText(), reset.GetRawText());
        Assert.DoesNotContain(scope.ServiceProvider.GetRequiredService<TestEmailSender>().Messages, m => m.Recipient == googleEmail);
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostAsJsonAsync("/api/auth/reset-password/verify",
            new { email = googleEmail, code = "123456" })).StatusCode);

        verifier.Payload = new() { Subject = await db.ExternalLogins.Where(x => x.UserId == user.Id)
            .Select(x => x.ProviderSubject).SingleAsync(), Email = user.Email, EmailVerified = true };
        db.ChangeTracker.Clear();
        await db.Users.Where(x => x.Id == user.Id).ExecuteUpdateAsync(x => x.SetProperty(u => u.AccountState, "Disabled"));
        Assert.Equal(HttpStatusCode.Forbidden, (await client.PostAsJsonAsync("/api/auth/google", new { idToken = "fixture" })).StatusCode);
    }

    private sealed class VerifiedGoogleFixture : IGoogleTokenVerifier
    {
        public GoogleJsonWebSignature.Payload Payload { get; set; } = new();
        public Task<GoogleJsonWebSignature.Payload> VerifyAsync(string token) => Task.FromResult(Payload);
    }

    private static async Task<User> SignInFixture(HttpClient client, IServiceProvider services, CoreUpDbContext db,
        string? password = null)
    {
        var id = Guid.NewGuid();
        var user = new User { Id = id, Username = "fixture_" + id.ToString("N")[..16],
            Email = $"{id:N}@example.invalid", EmailVerified = true, CreatedAt = DateTime.UtcNow };
        if (password is not null) user.PasswordHash = services.GetRequiredService<IPasswordHasher<User>>().HashPassword(user, password);
        db.Users.Add(user);
        await db.SaveChangesAsync();
        client.DefaultRequestHeaders.Authorization = new("Bearer", services.GetRequiredService<IJwtTokenService>().Create(user));
        return user;
    }

    private sealed class MutableClock(DateTimeOffset now) : TimeProvider
    {
        public override DateTimeOffset GetUtcNow() => now;
        public void Advance(TimeSpan elapsed) => now += elapsed;
    }
}
