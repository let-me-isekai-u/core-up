using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using CoreUp.Domain;
using CoreUp.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Xunit;

namespace CoreUp.Tests;

public sealed partial class PostgresCoreCatalogTests
{
    private const string SurveyPath = "/api/profile/readiness";
    private const string SurveyAssessment = SurveyPath + "/assessment";
    private const string SurveyTraining = SurveyPath + "/training";
    private const string SurveyNutrition = SurveyPath + "/nutrition";
    private const string ProposalPath = "/api/premium/training/proposals";

    [PostgresFact]
    public async Task SurveyDraftsArePrivateResumableAndReadinessMatchesFeatureRules()
    {
        await using var factory = Factory();
        using var client = factory.CreateClient();
        using var other = factory.CreateClient();
        using var scope = factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<CoreUpDbContext>();
        await db.Database.MigrateAsync();
        var route = SurveyPath + "?timeZoneId=" + Zone;
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync(route)).StatusCode);
        var questionnaireDraft = Step(null, null, null, new { questionnaireVersion = 1, answers = new int?[] { 0, null, 1 } });
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.PutAsJsonAsync(SurveyAssessment, questionnaireDraft)).StatusCode);
        var password = Guid.NewGuid().ToString("N");
        var user = await SignInFixture(client, scope.ServiceProvider, db, password);
        var otherUser = await SignInFixture(other, scope.ServiceProvider, db);
        var free = await Json(await client.GetAsync(route));
        Assert.Equal("Free", free.GetProperty("tier").GetString());
        Assert.True(free.GetProperty("surveyIncomplete").GetBoolean());
        Assert.Equal("NotApplicable", State(free, "nutrition"));
        var savedAssessment = await Json(await client.PutAsJsonAsync(SurveyAssessment, questionnaireDraft));
        Assert.Equal(3, savedAssessment.GetProperty("inputs").GetProperty("answers").GetArrayLength());
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PutAsJsonAsync(SurveyAssessment,
            Step(savedAssessment.GetProperty("revision").GetGuid(), null, null, new { questionnaireVersion = 1, answers = new[] { 3 } }))).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await client.PutAsJsonAsync(SurveyTraining,
            Step(null, null, null, new { preferredMinutes = 30 }))).StatusCode);

        Grant(db, user);
        Grant(db, otherUser);
        await db.SaveChangesAsync();
        var initial = await Json(await client.GetAsync(route));
        Assert.Equal("Premium", initial.GetProperty("tier").GetString());
        Assert.False(initial.GetProperty("trainingPlanReady").GetBoolean());
        Assert.True(initial.GetProperty("surveyIncomplete").GetBoolean());
        Assert.Equal("CompleteAssessment", initial.GetProperty("nextAction").GetString());

        var partial = Step(null, null, null, new { preferredMinutes = 30 });
        var trainingRevision = (await Json(await client.PutAsJsonAsync(SurveyTraining, partial))).GetProperty("revision").GetGuid();
        Assert.Equal(trainingRevision, (await Json(await client.PutAsJsonAsync(SurveyTraining, partial))).GetProperty("revision").GetGuid());
        Assert.Equal(HttpStatusCode.Conflict, (await client.PutAsJsonAsync(SurveyTraining,
            Step(null, null, null, new { preferredMinutes = 45 }))).StatusCode);

        using var restarted = factory.CreateClient();
        var authenticated = await Json(await restarted.PostAsJsonAsync("/api/auth/login", new { username = user.Username, password }));
        restarted.DefaultRequestHeaders.Authorization = new("Bearer", authenticated.GetProperty("accessToken").GetString());
        var resumed = await Json(await restarted.GetAsync(route));
        Assert.True(resumed.GetProperty("surveyIncomplete").GetBoolean());
        Assert.Equal(savedAssessment.GetProperty("revision").GetGuid(), resumed.GetProperty("assessmentDraft").GetProperty("revision").GetGuid());
        Assert.Equal(JsonValueKind.Null, (await Json(await other.GetAsync(route))).GetProperty("assessmentDraft").ValueKind);
        Assert.Equal(30, resumed.GetProperty("trainingDraft").GetProperty("inputs").GetProperty("preferredMinutes").GetInt32());
        Assert.Equal(JsonValueKind.Null, (await Json(await other.GetAsync(route))).GetProperty("trainingDraft").ValueKind);
        Assert.Equal(HttpStatusCode.Conflict, (await other.PutAsJsonAsync(SurveyTraining,
            Step(trainingRevision, null, null, new { preferredMinutes = 45 }))).StatusCode);

        Assert.Equal(HttpStatusCode.OK, (await restarted.PostAsJsonAsync("/api/profile/fitness-assessment", new
        {
            userSelectedLevel = "Beginner", answers = new[] { 0, 1, 1, 0, 1, 0, 0 }, shareMeasurements = false
        })).StatusCode);
        var trainingReadyDraft = await Json(await restarted.PutAsJsonAsync(SurveyTraining,
            Step(trainingRevision, "Granted", "training-v1", new { preferredMinutes = 30 })));
        const string checkInRoute = "/api/premium/check-ins";
        var checkIn = await Json(await restarted.PostAsJsonAsync(checkInRoute, new { timeZoneId = Zone,
            consentVersion = "health-check-in-v1", waistCm = 80 }));
        var recoveryRoute = $"{checkInRoute}/{checkIn.GetProperty("id").GetGuid()}/complete-recovery";
        var needsRecovery = await Json(await restarted.GetAsync(route));
        Assert.Equal(JsonValueKind.Null, needsRecovery.GetProperty("assessmentDraft").ValueKind);
        Assert.False(needsRecovery.GetProperty("trainingPlanReady").GetBoolean());
        Assert.Contains("painOrLimitation", Strings(needsRecovery.GetProperty("training").GetProperty("missingFields")));
        var recovery = new { recovery = "Recovered", painOrLimitation = false };
        Assert.Equal(HttpStatusCode.NotFound, (await other.PutAsJsonAsync(recoveryRoute, recovery)).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await restarted.PutAsJsonAsync(recoveryRoute, recovery)).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await restarted.PutAsJsonAsync(recoveryRoute, recovery)).StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, (await restarted.PutAsJsonAsync(recoveryRoute,
            new { recovery = "Partial", painOrLimitation = false })).StatusCode);
        var trainingReady = await Json(await restarted.GetAsync(route));
        Assert.True(trainingReady.GetProperty("trainingPlanReady").GetBoolean());
        Assert.False(trainingReady.GetProperty("nutritionReady").GetBoolean());
        Assert.Equal(JsonValueKind.Null, trainingReady.GetProperty("existingMeasurements").GetProperty("heightCm").ValueKind);
        Assert.False(await db.TrainingProposals.AnyAsync(x => x.UserId == user.Id));

        Assert.Equal(HttpStatusCode.BadRequest, (await restarted.PutAsJsonAsync(SurveyNutrition,
            Step(null, null, null, new { weightKg = 73 }))).StatusCode);
        var noScreening = await Json(await restarted.PutAsJsonAsync(SurveyNutrition,
            Step(null, "Granted", "nutrition-v1", new { })));
        var nutritionRevision = noScreening.GetProperty("revision").GetGuid();
        Assert.Equal("Incomplete", State(await Json(await restarted.GetAsync(route)), "nutrition"));
        var uncertain = await Json(await restarted.PutAsJsonAsync(SurveyNutrition,
            Step(nutritionRevision, "Granted", "nutrition-v1", new { screening = "Unsure", ageYears = 30 })));
        Assert.Equal("NeedsReview", State(await Json(await restarted.GetAsync(route)), "nutrition"));
        var nutritionInputs = new { screening = "NoListedFlags", ageYears = 30, heightCm = 172, weightKg = 73,
            equationBranch = "MaleCoefficient", includeFoodBasket = true, preference = "PlantBased", avoidedFoods = new[] { "hạt điều" } };
        var filledNutrition = await Json(await restarted.PutAsJsonAsync(SurveyNutrition,
            Step(uncertain.GetProperty("revision").GetGuid(), "Granted", "nutrition-v1", nutritionInputs)));
        var ready = await Json(await restarted.GetAsync(route));
        Assert.True(ready.GetProperty("nutritionReady").GetBoolean());
        Assert.True(ready.GetProperty("reeReady").GetBoolean());
        Assert.Equal("NeedsAvoidanceReview", ready.GetProperty("foodBasketStatus").GetString());
        Assert.Equal(HttpStatusCode.OK, (await restarted.PutAsJsonAsync("/api/profile/measurements",
            new { heightCm = 171, weightKg = 72 })).StatusCode);
        var stale = await Json(await restarted.GetAsync(route));
        Assert.True(stale.GetProperty("nutritionReady").GetBoolean());
        Assert.False(stale.GetProperty("reeReady").GetBoolean());
        Assert.Contains("confirmCurrentMeasurements", Strings(stale.GetProperty("reeMissingFields")));
        var reconfirmed = await Json(await restarted.PutAsJsonAsync(SurveyNutrition,
            Step(filledNutrition.GetProperty("revision").GetGuid(), "Granted", "nutrition-v1", nutritionInputs, true)));
        Assert.True((await Json(await restarted.GetAsync(route))).GetProperty("reeReady").GetBoolean());
        await Json(await restarted.PutAsJsonAsync(SurveyNutrition,
            Step(reconfirmed.GetProperty("revision").GetGuid(), "Declined", null, new { })));
        await Json(await restarted.PutAsJsonAsync(SurveyTraining,
            Step(trainingReadyDraft.GetProperty("revision").GetGuid(), "Declined", null, new { })));
        var skipped = await Json(await restarted.GetAsync(route));
        Assert.Equal("OptionalSkipped", State(skipped, "training"));
        Assert.Equal("OptionalSkipped", State(skipped, "nutrition"));
        Assert.True(skipped.GetProperty("standardWorkoutAvailable").GetBoolean());
        Assert.Equal("InsufficientData", (await Json(await restarted.PostAsJsonAsync(ProposalPath,
            new { timeZoneId = Zone, consentVersion = "training-v1", preferredMinutes = 30 }))).GetProperty("status").GetString());
    }

    [PostgresFact]
    public async Task DeferredProposalCanBeRediscoveredButChangedInputsBlockPersonalizedSchedule()
    {
        await using var factory = Factory();
        using var client = factory.CreateClient();
        using var other = factory.CreateClient();
        using var scope = factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<CoreUpDbContext>();
        await db.Database.MigrateAsync();
        var user = await SignInFixture(client, scope.ServiceProvider, db);
        var anotherUser = await SignInFixture(other, scope.ServiceProvider, db);
        Grant(db, user);
        Grant(db, anotherUser);
        await db.SaveChangesAsync();
        Assert.Equal(HttpStatusCode.OK, (await client.PostAsJsonAsync("/api/profile/fitness-assessment", Assessment("Beginner"))).StatusCode);
        await Json(await client.PostAsJsonAsync("/api/premium/check-ins", new { timeZoneId = Zone,
            consentVersion = "health-check-in-v1", recovery = "Recovered", painOrLimitation = false }));
        var input = new { timeZoneId = Zone, consentVersion = "training-v1", preferredMinutes = 30 };
        var proposal = await Json(await client.PostAsJsonAsync(ProposalPath, input));
        var id = proposal.GetProperty("id").GetGuid();
        var decision = $"{ProposalPath}/{id}/decision";
        await Json(await client.PostAsJsonAsync(decision, new { decision = "Defer" }));
        const string resumable = ProposalPath + "/resumable";
        using var newClient = factory.CreateClient();
        newClient.DefaultRequestHeaders.Authorization = client.DefaultRequestHeaders.Authorization;
        var candidate = await Json(await newClient.GetAsync(resumable));
        Assert.Equal("Available", candidate.GetProperty("status").GetString());
        Assert.Equal("Deferred", candidate.GetProperty("proposal").GetProperty("state").GetString());
        Assert.Equal("None", (await Json(await other.GetAsync(resumable))).GetProperty("status").GetString());
        Assert.Equal(HttpStatusCode.NotFound, (await other.GetAsync($"{ProposalPath}/{id}")).StatusCode);

        var accepted = await Json(await client.PostAsJsonAsync(decision, new { decision = "Accept" }));
        var planId = accepted.GetProperty("workoutPlanId").GetGuid();
        var days = await db.CoreCalendarDays.AsNoTracking().Where(x => x.WorkoutPlanId == planId).ToListAsync();
        var day = days.First(x => x.Kind == CoreDayKind.Workout);
        var rest = days.First(x => x.Kind is CoreDayKind.Rest or CoreDayKind.Recovery);
        var pending = await Json(await client.PostAsJsonAsync(ProposalPath, input));
        var pendingId = pending.GetProperty("id").GetGuid();
        Assert.Equal(HttpStatusCode.OK, (await client.PutAsJsonAsync("/api/profile/measurements", new { heightCm = 174, weightKg = 72 })).StatusCode);
        Assert.Equal("Available", (await Json(await client.GetAsync(resumable))).GetProperty("status").GetString());
        Assert.Equal(HttpStatusCode.OK, (await client.PostAsJsonAsync("/api/profile/fitness-assessment", new
        {
            userSelectedLevel = "Beginner", answers = new[] { 0, 2, 1, 0, 1, 0, 0 }, shareMeasurements = false
        })).StatusCode);
        Assert.Equal("Stale", (await Json(await client.GetAsync(resumable))).GetProperty("status").GetString());
        Assert.Equal(HttpStatusCode.Conflict, (await client.PostAsJsonAsync($"{ProposalPath}/{pendingId}/decision",
            new { decision = "Accept" })).StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, (await client.PostAsJsonAsync($"/api/premium/calendar/days/{day.Id}/reschedule",
            new { localDate = rest.LocalDate })).StatusCode);
        Assert.True((await Json(await client.GetAsync(SurveyPath + "?timeZoneId=" + Zone)))
            .GetProperty("scheduledPlanNeedsReview").GetBoolean());
    }

    private static object Step(Guid? revision, string? consent, string? consentVersion, object inputs, bool confirmCurrentMeasurements = false) =>
        new { revision, consent, consentVersion, inputs, confirmCurrentMeasurements };

    private static string? State(JsonElement readiness, string section) => readiness.GetProperty(section).GetProperty("status").GetString();

    private static IEnumerable<string?> Strings(JsonElement value) => value.EnumerateArray().Select(x => x.GetString());

    private static void Grant(CoreUpDbContext db, User user) => db.PremiumEntitlements.Add(new()
    {
        Id = Guid.NewGuid(), UserId = user.Id, GrantedAt = DateTime.UtcNow, CreatedAt = DateTime.UtcNow,
        UpdatedAt = DateTime.UtcNow, Revision = 1
    });
}
