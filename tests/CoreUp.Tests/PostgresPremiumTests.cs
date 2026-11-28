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
using Npgsql;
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
        const string coach = "/api/premium/calendar/coach-today?timeZoneId=America/Los_Angeles";
        async Task<JsonElement> Coach() => await Json(await client.GetAsync(coach));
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
        var id = proposal.GetProperty("id").GetGuid();
        var decide = $"{proposals}/{id}/decision";
        Assert.Equal("Pending", proposal.GetProperty("state").GetString());
        Assert.Equal("ProposalPending", (await Coach()).GetProperty("status").GetString());
        Assert.All(proposal.GetProperty("preview").GetProperty("exercises").EnumerateArray(), x =>
            Assert.NotEqual("hollow-body-hold", x.GetProperty("slug").GetString()));
        Assert.Equal(0, (await Json(await client.GetAsync(calendar))).GetProperty("planned").GetInt32());
        Assert.Equal("Deferred", (await Json(await client.PostAsJsonAsync(decide, new { decision = "Defer" }))).GetProperty("state").GetString());
        Assert.Equal("ProposalDeferred", (await Coach()).GetProperty("status").GetString());
        var stale = await Json(await client.PostAsJsonAsync(proposals, input));
        var accepted = await Json(await client.PostAsJsonAsync(decide, new { decision = "Accept" }));
        Assert.Equal("Accepted", accepted.GetProperty("state").GetString());
        var plan = accepted.GetProperty("workoutPlanId").GetGuid();
        var acceptedCoach = await Coach();
        Assert.Equal("StartsLater", acceptedCoach.GetProperty("status").GetString());
        Assert.Equal("2026-11-30", acceptedCoach.GetProperty("today").GetString());
        Assert.Equal("2026-12-01", acceptedCoach.GetProperty("startsOn").GetString());
        Assert.Equal(Zone, acceptedCoach.GetProperty("timeZoneId").GetString());
        Assert.Equal(JsonValueKind.Null, acceptedCoach.GetProperty("day").ValueKind);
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
        var coachWorkout = await Coach();
        Assert.Equal("Workout", coachWorkout.GetProperty("status").GetString());
        Assert.Equal(actualDayId, coachWorkout.GetProperty("day").GetProperty("scheduleDayId").GetGuid());
        Assert.Equal(plan, coachWorkout.GetProperty("day").GetProperty("workoutPlanId").GetGuid());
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
        var coachCompleted = await Coach();
        Assert.Equal("Completed", coachCompleted.GetProperty("status").GetString());
        Assert.Equal(1, coachCompleted.GetProperty("day").GetProperty("actualCompletedSessions").GetInt32());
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
    public async Task SandboxPayment_RequiresExactOptInForDemoDatabase()
    {
        await using var baseFactory = Factory();
        await using var factory = baseFactory.WithWebHostBuilder(builder =>
            builder.ConfigureServices(services => services.Configure<PremiumPaymentOptions>(options =>
            {
                options.EnableDevelopmentSandbox = true;
                options.SandboxWebhookKey = SandboxKey;
                options.SandboxDevelopmentDatabase = "coreup_demo_opted_in";
            })));
        using var scope = factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<CoreUpDbContext>();
        var connection = new NpgsqlConnectionStringBuilder(db.Database.GetConnectionString())
        {
            Database = "coreup_demo_other"
        };
        db.Database.SetConnectionString(connection.ConnectionString);
        var payments = scope.ServiceProvider.GetRequiredService<PremiumPaymentService>();

        var offer = await payments.GetOfferAsync(Guid.NewGuid(), default);
        Assert.False(offer.Available);
        Assert.Equal("Unavailable", offer.Mode);
    }

    [PostgresFact]
    public async Task SandboxPayment_RequiresVerifiedMatchingReceiptAndGrantsOnce()
    {
        await using var baseFactory = Factory();
        await using var factory = baseFactory.WithWebHostBuilder(builder => builder.ConfigureServices(services =>
            services.Configure<PremiumPaymentOptions>(x =>
            {
                x.EnableDevelopmentSandbox = true;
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
        var reference = order.GetProperty("transferReference").GetString()!;
        Assert.Matches("^CUP[A-F0-9]{20}$", reference);
        Assert.Equal(10_000, order.GetProperty("amount").GetInt64());
        Assert.Equal(JsonValueKind.Null, order.GetProperty("transfer").ValueKind);
        Assert.Equal($"COREUP-SANDBOX:{reference}", order.GetProperty("qrPayload").GetString());
        var qrPath = order.GetProperty("sandboxQrPath").GetString();
        var png = await client.GetByteArrayAsync(qrPath);
        Assert.Equal(new byte[] { 137, 80, 78, 71, 13, 10, 26, 10 }, png[..8]);
        Assert.Equal(HttpStatusCode.NotFound, (await other.GetAsync(qrPath)).StatusCode);
        var payment = new VerifiedPayment(id, reference, Guid.NewGuid().ToString("N"), "Paid", 10_000, "VND", DateTimeOffset.UtcNow);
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
        var nextOrder = await Json(await other.PostAsync(orders, null));
        var next = nextOrder.GetProperty("id").GetGuid();
        var nextRef = nextOrder.GetProperty("transferReference").GetString()!;
        Assert.NotEqual(reference, nextRef);
        Assert.Equal(HttpStatusCode.Conflict, await Send(payment with { OrderId = next, ProviderOrderReference = nextRef,
            PaidAtUtc = DateTimeOffset.UtcNow }));
        Assert.Equal("Cancelled", (await Json(await other.PostAsync($"{orders}/{next}/cancel", null))).GetProperty("status").GetString());
        Assert.Equal(HttpStatusCode.Conflict, await Send(payment with { OrderId = next, ProviderOrderReference = nextRef,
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
            var oldOrder = await Json(await authenticated.PostAsync(orders, null));
            var old = oldOrder.GetProperty("id").GetGuid();
            var oldPaidAt = clock.GetUtcNow();
            Assert.Equal(oldPaidAt.AddMinutes(15), oldOrder.GetProperty("expiresAtUtc").GetDateTimeOffset());
            clock.Advance(TimeSpan.FromMinutes(15));
            await WriteReceipt(old, oldOrder.GetProperty("transferReference").GetString()!, oldPaidAt);
            Assert.Equal("Expired", (await Json(await authenticated.GetAsync($"{orders}/{old}"))).GetProperty("status").GetString());
            Assert.Null((await Json(await authenticated.GetAsync($"{orders}/{old}"))).GetProperty("sandboxQrPath").GetString());
            Assert.Equal(HttpStatusCode.Conflict,
                (await authenticated.PostAsync($"{orders}/{old}/reconcile", null)).StatusCode);
            Assert.False((await Json(await authenticated.GetAsync("/api/account/entitlement"))).GetProperty("hasPremium").GetBoolean());

            var freshOrder = await Json(await authenticated.PostAsync(orders, null));
            var fresh = freshOrder.GetProperty("id").GetGuid();
            Assert.Equal("Pending", (await Json(await authenticated.PostAsync($"{orders}/{fresh}/reconcile", null))).GetProperty("status").GetString());
            await WriteReceipt(fresh, freshOrder.GetProperty("transferReference").GetString()!, clock.GetUtcNow());
            Assert.Equal("Paid", (await Json(await authenticated.PostAsync($"{orders}/{fresh}/reconcile", null))).GetProperty("status").GetString());
            Assert.True((await Json(await authenticated.GetAsync("/api/account/entitlement"))).GetProperty("hasPremium").GetBoolean());

            Task WriteReceipt(Guid id, string reference, DateTimeOffset paidAt)
            {
                var body = JsonSerializer.SerializeToUtf8Bytes(new VerifiedPayment(id, reference, Guid.NewGuid().ToString("N"),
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

    [PostgresFact]
    public async Task SandboxPayment_LocalOperatorConfirmsOnceAndBuyerObservesPaid()
    {
        var clock = new MutableClock(new(2026, 11, 27, 12, 0, 0, TimeSpan.Zero));
        await using var baseFactory = Factory();
        await using var factory = baseFactory.WithWebHostBuilder(builder => builder.ConfigureServices(services =>
        {
            services.RemoveAll<TimeProvider>();
            services.AddSingleton<TimeProvider>(clock);
            services.Configure<PremiumPaymentOptions>(settings =>
            {
                settings.EnableDevelopmentSandbox = true;
                settings.SandboxWebhookKey = SandboxKey;
            });
        }));
        using var client = factory.CreateClient();
        await using var scope = factory.Services.CreateAsyncScope();
        var db = scope.ServiceProvider.GetRequiredService<CoreUpDbContext>();
        await db.Database.MigrateAsync();
        var user = await SignInFixture(client, scope.ServiceProvider, db);

        const string path = "/api/premium/payments/orders";
        var order = await Json(await client.PostAsync(path, null));
        var id = order.GetProperty("id").GetGuid();
        Assert.Equal("Pending", order.GetProperty("status").GetString());
        var forgedRequest = await Json(await client.PostAsJsonAsync($"{path}/{id}/reconcile", new { status = "Paid" }));
        Assert.Equal("Pending", forgedRequest.GetProperty("status").GetString());
        Assert.False((await Json(await client.GetAsync("/api/account/entitlement"))).GetProperty("hasPremium").GetBoolean());

        async Task<PaymentOrderResponse> Confirm()
        {
            await using var command = factory.Services.CreateAsyncScope();
            return await command.ServiceProvider.GetRequiredService<PremiumPaymentService>().ConfirmSandboxAsync(id, default);
        }
        var confirmations = await Task.WhenAll(Confirm(), Confirm());
        Assert.All(confirmations, result => Assert.Equal("Paid", result.Status));
        var paid = await Json(await client.PostAsync($"{path}/{id}/reconcile", null));
        Assert.Equal("Paid", paid.GetProperty("status").GetString());
        Assert.Equal(JsonValueKind.Null, paid.GetProperty("qrPayload").ValueKind);
        Assert.Equal(HttpStatusCode.Conflict, (await client.PostAsync(path, null)).StatusCode);
        var entitlement = await Json(await client.GetAsync("/api/account/entitlement"));
        Assert.True(entitlement.GetProperty("hasPremium").GetBoolean());
        Assert.Equal(clock.GetUtcNow().AddDays(30), entitlement.GetProperty("expiresAt").GetDateTimeOffset());
        Assert.Equal("SandboxBankTransfer", entitlement.GetProperty("source").GetString());
        Assert.Equal(1, await db.AdminAuditEvents.CountAsync(x => x.TargetUserId == user.Id && x.Action == "SandboxPaymentVerified"));
    }

    [PostgresFact]
    public async Task BankCheckout_DisabledWithoutReviewedSourceEvenWhenTermsAreConfigured()
    {
        await using var baseFactory = Factory();
        await using var factory = baseFactory.WithWebHostBuilder(builder => builder.ConfigureServices(services =>
            services.Configure<PremiumPaymentOptions>(ConfigureBankTransfer)));
        using var client = factory.CreateClient();
        using var scope = factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<CoreUpDbContext>();
        await db.Database.MigrateAsync();
        var user = await SignInFixture(client, scope.ServiceProvider, db);

        const string path = "/api/premium/payments";
        var offer = await Json(await client.GetAsync(path + "/offer"));
        Assert.False(offer.GetProperty("available").GetBoolean());
        Assert.Equal("Unavailable", offer.GetProperty("mode").GetString());
        Assert.Equal(HttpStatusCode.ServiceUnavailable, (await client.PostAsync(path + "/orders", null)).StatusCode);
        Assert.False(await db.PremiumPaymentOrders.AnyAsync(x => x.UserId == user.Id));
    }

    [PostgresFact]
    public async Task BankCheckout_ReadOnlySourceCannotOpenCheckoutOrSettleExistingOrder()
    {
        await using var baseFactory = Factory();
        await using var factory = baseFactory.WithWebHostBuilder(builder => builder.ConfigureServices(services =>
        {
            services.Configure<PremiumPaymentOptions>(ConfigureBankTransfer);
            services.AddScoped<IPremiumBankTransferSource, UnverifiedBankSource>();
        }));
        using var client = factory.CreateClient();
        using var scope = factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<CoreUpDbContext>();
        await db.Database.MigrateAsync();
        var user = await SignInFixture(client, scope.ServiceProvider, db);
        var now = DateTime.UtcNow;
        var order = new PremiumPaymentOrder
        {
            Id = Guid.NewGuid(), UserId = user.Id, Provider = "TpBankTransfer", Product = "PremiumBankTransfer",
            Currency = "VND", Amount = 10_000, EntitlementDays = 30, CreatedAtUtc = now, ExpiresAtUtc = now.AddMinutes(15),
            ProviderOrderReference = "CUP" + Guid.NewGuid().ToString("N")[..20].ToUpperInvariant(),
            ReceivingAccount = "0000000", ReceivingName = "FIXTURE"
        };
        db.PremiumPaymentOrders.Add(order);
        await db.SaveChangesAsync();

        const string path = "/api/premium/payments";
        Assert.False((await Json(await client.GetAsync(path + "/offer"))).GetProperty("available").GetBoolean());
        Assert.Equal(HttpStatusCode.ServiceUnavailable, (await client.PostAsync(path + "/orders", null)).StatusCode);
        var document = await Json(await client.GetAsync($"{path}/orders/{order.Id}"));
        Assert.Equal(JsonValueKind.Null, document.GetProperty("transfer").ValueKind);
        Assert.Equal(JsonValueKind.Null, document.GetProperty("qrPayload").ValueKind);
        Assert.Equal(HttpStatusCode.ServiceUnavailable, (await client.GetAsync($"{path}/orders/{order.Id}/qr")).StatusCode);
        var result = await Json(await client.PostAsync($"{path}/orders/{order.Id}/reconcile", null));
        Assert.Equal("Pending", result.GetProperty("status").GetString());
        Assert.Equal(JsonValueKind.Null, result.GetProperty("transfer").ValueKind);
        Assert.False(await db.PremiumEntitlements.AnyAsync(x => x.UserId == user.Id));
    }

    private sealed class UnverifiedBankSource : IPremiumBankTransferSource
    {
        public Task<IReadOnlyList<BankTransferEvidence>> FindTransfersAsync(PremiumPaymentOrder order, CancellationToken ct) =>
            throw new InvalidOperationException("Read-only sources must never be called by settlement.");
    }

    [PostgresFact]
    public async Task BankCheckout_TingoCandidateFlagsReviewWithoutGrantingPremium()
    {
        var sheet = new ReviewSheetFixture();
        await using var baseFactory = Factory();
        await using var factory = baseFactory.WithWebHostBuilder(builder => builder.ConfigureServices(services =>
        {
            services.RemoveAll<ITingoSheetOrderReview>();
            services.AddSingleton<ITingoSheetOrderReview>(sheet);
        }));
        using var client = factory.CreateClient();
        await using var scope = factory.Services.CreateAsyncScope();
        var db = scope.ServiceProvider.GetRequiredService<CoreUpDbContext>();
        await db.Database.MigrateAsync();
        var user = await SignInFixture(client, scope.ServiceProvider, db);
        var reference = "CUP" + Guid.NewGuid().ToString("N")[..20].ToUpperInvariant();
        var now = DateTime.UtcNow;
        var order = new PremiumPaymentOrder
        {
            Id = Guid.NewGuid(), UserId = user.Id, Provider = "TpBankTransfer", Product = "PremiumBankTransfer",
            Currency = "VND", Amount = 10_000, EntitlementDays = 30, CreatedAtUtc = now, ExpiresAtUtc = now.AddMinutes(15),
            ProviderOrderReference = reference, ReceivingAccount = "0000000", ReceivingName = "FIXTURE"
        };
        db.PremiumPaymentOrders.Add(order);
        await db.SaveChangesAsync();

        const string payments = "/api/premium/payments";
        var offer = await Json(await client.GetAsync(payments + "/offer"));
        Assert.False(offer.GetProperty("available").GetBoolean());
        Assert.Equal(order.Id, offer.GetProperty("openOrder").GetProperty("id").GetGuid());
        Assert.Equal(JsonValueKind.Null, offer.GetProperty("openOrder").GetProperty("transfer").ValueKind);
        var status = $"{payments}/orders/{order.Id}";
        Assert.Equal("Pending", (await Json(await client.PostAsync(status + "/reconcile", null))).GetProperty("status").GetString());
        sheet.Unavailable = true;
        Assert.Equal(HttpStatusCode.ServiceUnavailable, (await client.PostAsync(status + "/reconcile", null)).StatusCode);
        Assert.Equal("Pending", (await Json(await client.GetAsync(status))).GetProperty("status").GetString());
        sheet.Unavailable = false;
        sheet.Candidates = [new(2, reference, 10_000)];
        Assert.Equal("NeedsReview", (await Json(await client.PostAsync(status + "/reconcile", null))).GetProperty("status").GetString());
        Assert.False((await Json(await client.GetAsync("/api/account/entitlement"))).GetProperty("hasPremium").GetBoolean());
        Assert.False(await db.AdminAuditEvents.AnyAsync(x => x.TargetUserId == user.Id && x.Action == "BankTransferVerified"));
        db.ChangeTracker.Clear();
        var persisted = await db.PremiumPaymentOrders.FindAsync(order.Id);
        Assert.Null(persisted!.TransactionReference);
        Assert.Null(persisted.VerifiedAtUtc);
    }

    private sealed class ReviewSheetFixture : ITingoSheetOrderReview
    {
        public bool Enabled => true;
        public bool Unavailable { get; set; }
        public IReadOnlyList<TingoSheetCandidate> Candidates { get; set; } = [];
        public Task<IReadOnlyList<TingoSheetCandidate>> FindCandidatesAsync(string reference, CancellationToken ct) =>
            Unavailable ? throw new AppException(503, "Sheet fixture unavailable.") : Task.FromResult(Candidates);
    }

    [PostgresFact]
    public async Task BankCheckout_AuthenticExactTransferGrantsOnceAndConflictingEvidenceNeedsReview()
    {
        var source = new BankTransferFixture();
        var clock = new MutableClock(new(2026, 11, 27, 12, 0, 0, TimeSpan.Zero));
        await using var baseFactory = Factory();
        await using var factory = baseFactory.WithWebHostBuilder(builder => builder.ConfigureServices(services =>
        {
            services.Configure<PremiumPaymentOptions>(ConfigureBankTransfer);
            services.AddSingleton<IPremiumBankTransferSource>(source);
            services.RemoveAll<TimeProvider>();
            services.AddSingleton<TimeProvider>(clock);
        }));
        using var scope = factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<CoreUpDbContext>();
        await db.Database.MigrateAsync();
        const string api = "/api/premium/payments";
        const string orders = api + "/orders";
        var failureCases = new Func<BankTransferEvidence, IReadOnlyList<BankTransferEvidence>>[]
        {
            row => [row with { IsAuthenticated = false }],
            row => [row with { IsIncoming = false }],
            row => [row with { TransactionId = null }],
            row => [row with { Content = "X" + row.Content }],
            row => [row with { Content = row.Content + " EXTRA CUP00000000000000000000" }],
            row => [row with { Amount = row.Amount - 1 }],
            row => [row with { Currency = "USD" }],
            row => [row with { ReceivingAccount = "0001" }],
            row => [row with { PaidAtUtc = row.PaidAtUtc?.AddMinutes(20) }],
            row => [row, row with { Amount = row.Amount - 1 }],
        };
        foreach (var failure in failureCases)
        {
            using var tester = factory.CreateClient();
            await SignInFixture(tester, scope.ServiceProvider, db);
            var pending = await Json(await tester.PostAsync(orders, null));
            var id = pending.GetProperty("id").GetGuid();
            var evidence = Evidence(pending);
            source.Transfers[id] = failure(evidence);
            var review = await Json(await tester.PostAsync($"{orders}/{id}/reconcile", null));
            Assert.Equal("NeedsReview", review.GetProperty("status").GetString());
            Assert.Equal(JsonValueKind.Null, review.GetProperty("transfer").ValueKind);
            source.Transfers[id] = [evidence];
            Assert.Equal("NeedsReview", (await Json(await tester.PostAsync($"{orders}/{id}/reconcile", null))).GetProperty("status").GetString());
            Assert.False((await Json(await tester.GetAsync("/api/account/entitlement"))).GetProperty("hasPremium").GetBoolean());
        }

        using var first = factory.CreateClient();
        using var other = factory.CreateClient();
        var firstUser = await SignInFixture(first, scope.ServiceProvider, db);
        var secondUser = await SignInFixture(other, scope.ServiceProvider, db);
        Assert.True((await Json(await first.GetAsync(api + "/offer"))).GetProperty("available").GetBoolean());
        var order = await Json(await first.PostAsync(orders, null));
        var id1 = order.GetProperty("id").GetGuid();
        Assert.Equal(id1, (await Json(await first.PostAsync(orders, null))).GetProperty("id").GetGuid());
        Assert.Equal(id1, (await Json(await first.GetAsync(api + "/offer"))).GetProperty("openOrder").GetProperty("id").GetGuid());
        var transfer = order.GetProperty("transfer");
        Assert.Equal("TPBank", transfer.GetProperty("bank").GetString());
        Assert.Equal(10_000, order.GetProperty("amount").GetInt64());
        Assert.Equal(clock.GetUtcNow().AddMinutes(15), order.GetProperty("expiresAtUtc").GetDateTimeOffset());
        Assert.Matches("^CUP[A-F0-9]{20}$", order.GetProperty("transferReference").GetString()!);
        var payload = order.GetProperty("qrPayload").GetString()!;
        Assert.Contains("0006970423", payload);
        Assert.Contains("540510000", payload);
        Assert.Contains("0823" + order.GetProperty("transferReference").GetString(), payload);
        Assert.Matches("6304[0-9A-F]{4}$", payload);
        var qrPath = transfer.GetProperty("qrPath").GetString();
        var qr = await first.GetAsync(qrPath);
        Assert.Equal(HttpStatusCode.OK, qr.StatusCode);
        Assert.Equal("image/png", qr.Content.Headers.ContentType?.MediaType);
        var png = await qr.Content.ReadAsByteArrayAsync();
        Assert.Equal(new byte[] { 137, 80, 78, 71, 13, 10, 26, 10 }, png[..8]);
        Assert.Equal(HttpStatusCode.NotFound, (await other.GetAsync(qrPath)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await other.GetAsync($"{orders}/{id1}")).StatusCode);
        Assert.Equal("Pending", (await Json(await first.PostAsync($"{orders}/{id1}/reconcile", null))).GetProperty("status").GetString());
        source.FailureOnce = id1;
        Assert.Equal(HttpStatusCode.ServiceUnavailable, (await first.PostAsync($"{orders}/{id1}/reconcile", null)).StatusCode);
        Assert.Equal("Pending", (await Json(await first.GetAsync($"{orders}/{id1}"))).GetProperty("status").GetString());

        var second = await Json(await other.PostAsync(orders, null));
        var id2 = second.GetProperty("id").GetGuid();
        var secondPng = await other.GetByteArrayAsync(second.GetProperty("transfer").GetProperty("qrPath").GetString());
        Assert.False(png.SequenceEqual(secondPng));
        var shared = Evidence(order);
        source.Transfers[id1] = [shared, shared];
        source.Transfers[id2] = [Evidence(second) with { TransactionId = shared.TransactionId }];
        var results = await Task.WhenAll(first.PostAsync($"{orders}/{id1}/reconcile", null),
            other.PostAsync($"{orders}/{id2}/reconcile", null));
        var statuses = await Task.WhenAll(results.Select(Json));
        Assert.Equal(new[] { "NeedsReview", "Paid" }, statuses.Select(x => x.GetProperty("status").GetString()).Order().ToArray());
        var winner = statuses[0].GetProperty("status").GetString() == "Paid" ? first : other;
        var winnerId = ReferenceEquals(winner, first) ? id1 : id2;
        Assert.Equal("Paid", (await Json(await winner.PostAsync($"{orders}/{winnerId}/reconcile", null))).GetProperty("status").GetString());
        Assert.Equal(HttpStatusCode.Conflict, (await winner.PostAsync(orders, null)).StatusCode);
        var granted = await Json(await winner.GetAsync("/api/account/entitlement"));
        Assert.True(granted.GetProperty("hasPremium").GetBoolean());
        Assert.Equal(clock.GetUtcNow().AddDays(30), granted.GetProperty("expiresAt").GetDateTimeOffset());
        Assert.Equal(1, await db.AdminAuditEvents.CountAsync(x => x.Action == "BankTransferVerified" &&
            (x.TargetUserId == firstUser.Id || x.TargetUserId == secondUser.Id)));

        using var delayed = factory.CreateClient();
        await SignInFixture(delayed, scope.ServiceProvider, db);
        var lateOrder = await Json(await delayed.PostAsync(orders, null));
        var lateId = lateOrder.GetProperty("id").GetGuid();
        var onTimeTransfer = Evidence(lateOrder);
        clock.Advance(TimeSpan.FromMinutes(16));
        Assert.Equal("Expired", (await Json(await delayed.GetAsync($"{orders}/{lateId}"))).GetProperty("status").GetString());
        source.Transfers[lateId] = [onTimeTransfer]; // Delivered late, with an authenticated in-window bank timestamp.
        Assert.Equal("Paid", (await Json(await delayed.PostAsync($"{orders}/{lateId}/reconcile", null))).GetProperty("status").GetString());

        BankTransferEvidence Evidence(JsonElement item) => new(true, true, Guid.NewGuid().ToString("N"),
            item.GetProperty("transferReference").GetString(), item.GetProperty("amount").GetInt64(), "VND",
            "TPBank", item.GetProperty("transfer").GetProperty("account").GetString(), clock.GetUtcNow());
    }

    private static void ConfigureBankTransfer(PremiumPaymentOptions settings)
    {
        settings.EnableInternalBankTransfer = true;
        settings.BankTransferReceivingAccount = "0000000";
        settings.BankTransferReceivingName = "TEST FIXTURE";
    }

    private sealed class BankTransferFixture : IPremiumBankTransferSource
    {
        public bool CanVerifyTransactions => true;
        public Dictionary<Guid, IReadOnlyList<BankTransferEvidence>> Transfers { get; } = [];
        public Guid? FailureOnce { get; set; }
        public Task<IReadOnlyList<BankTransferEvidence>> FindTransfersAsync(PremiumPaymentOrder order, CancellationToken ct)
        {
            if (FailureOnce == order.Id)
            {
                FailureOnce = null;
                throw new AppException(503, "Fixture source unavailable.");
            }
            return Task.FromResult(Transfers.GetValueOrDefault(order.Id) ?? []);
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
