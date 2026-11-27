using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using CoreUp.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

namespace CoreUp.Tests;

public sealed partial class PostgresCoreCatalogTests
{
    private const string MeasurementsPath = "/api/profile/measurements";

    [PostgresFact]
    public async Task FreeMeasurementsCreateAnOptionalProfileAndKeepWeightHistoryAcrossSessions()
    {
        await using var factory = Factory();
        using var client = factory.CreateClient();
        using var scope = factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<CoreUpDbContext>();
        await db.Database.MigrateAsync();
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.PutAsJsonAsync(MeasurementsPath,
            new { heightCm = 170 })).StatusCode);
        var password = Guid.NewGuid().ToString("N");
        var user = await SignInFixture(client, scope.ServiceProvider, db, password);
        Assert.Equal(HttpStatusCode.NotFound, (await client.GetAsync("/api/profile")).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PutAsJsonAsync(MeasurementsPath, new { })).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PutAsJsonAsync(MeasurementsPath,
            new { heightCm = 1.7, weightKg = 80 })).StatusCode);

        var partial = await Json(await client.PutAsJsonAsync(MeasurementsPath, new { heightCm = 180 }));
        Assert.Equal(180m, partial.GetProperty("heightCm").GetDecimal());
        Assert.Equal(JsonValueKind.Null, partial.GetProperty("bmi").ValueKind);
        Assert.Equal(JsonValueKind.Null, partial.GetProperty("assessment").ValueKind);
        Assert.False(await db.WorkoutPlans.AnyAsync(x => x.UserId == user.Id));

        var complete = await Json(await client.PutAsJsonAsync(MeasurementsPath, new { heightCm = 180, weightKg = 80 }));
        Assert.Equal(24.7m, complete.GetProperty("bmi").GetDecimal());
        Assert.Equal(JsonValueKind.Null, complete.GetProperty("bmiCategory").ValueKind);
        Assert.Equal(24.69m, await db.UserProfiles.Where(x => x.UserId == user.Id).Select(x => x.Bmi).SingleAsync());
        await Json(await client.PutAsJsonAsync(MeasurementsPath, new { heightCm = 179, weightKg = 80 }));
        Assert.Equal(1, await db.WeightRecords.CountAsync(x => x.UserId == user.Id));

        var youngerBirthDate = DateOnly.FromDateTime(DateTime.UtcNow).AddYears(-17);
        await db.UserProfiles.Where(x => x.UserId == user.Id).ExecuteUpdateAsync(update => update
            .SetProperty(x => x.DateOfBirth, youngerBirthDate)
            .SetProperty(x => x.BmiCategory, CoreUp.Domain.BmiCategory.Overweight));
        var legacy = await Json(await client.GetAsync("/api/profile"));
        Assert.Equal(JsonValueKind.Null, legacy.GetProperty("bmiCategory").ValueKind);
        var updated = await Json(await client.PutAsJsonAsync(MeasurementsPath, new { heightCm = 180, weightKg = 82 }));
        Assert.Equal(25.3m, updated.GetProperty("bmi").GetDecimal());
        Assert.Equal(JsonValueKind.Null, updated.GetProperty("bmiCategory").ValueKind);
        var weights = await Json(await client.GetAsync("/api/weight-records"));
        Assert.Equal(new[] { 80m, 82m }, weights.EnumerateArray().Select(x => x.GetProperty("weightKg").GetDecimal()));

        using var nextSession = factory.CreateClient();
        var auth = await Json(await nextSession.PostAsJsonAsync("/api/auth/login", new { username = user.Username, password }));
        nextSession.DefaultRequestHeaders.Authorization = new("Bearer", auth.GetProperty("accessToken").GetString());
        var restored = await Json(await nextSession.GetAsync("/api/profile"));
        Assert.Equal(82m, restored.GetProperty("weightKg").GetDecimal());
        Assert.Equal(25.3m, restored.GetProperty("bmi").GetDecimal());

        var weightOnly = await Json(await nextSession.PutAsJsonAsync(MeasurementsPath, new { weightKg = 82 }));
        Assert.Equal(JsonValueKind.Null, weightOnly.GetProperty("heightCm").ValueKind);
        Assert.Equal(JsonValueKind.Null, weightOnly.GetProperty("bmi").ValueKind);
        Assert.Equal(2, await db.WeightRecords.CountAsync(x => x.UserId == user.Id));
        await Json(await nextSession.PostAsJsonAsync("/api/weight-records", new { weightKg = 81.6 }));
        Assert.Equal(81.6m, (await Json(await nextSession.GetAsync("/api/profile"))).GetProperty("weightKg").GetDecimal());
    }

    [PostgresFact]
    public async Task PremiumCreatesCoreScheduleWithoutBmiAndMeasurementsDoNotRewriteIt()
    {
        await using var factory = Factory();
        using var client = factory.CreateClient();
        using var scope = factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<CoreUpDbContext>();
        await db.Database.MigrateAsync();
        var user = await SignInFixture(client, scope.ServiceProvider, db);
        Grant(db, user);
        await db.SaveChangesAsync();

        var route = SurveyPath + "?timeZoneId=" + Zone;
        var initial = await Json(await client.GetAsync(route));
        Assert.Equal("Premium", initial.GetProperty("tier").GetString());
        Assert.Equal(JsonValueKind.Null, initial.GetProperty("existingMeasurements").GetProperty("weightKg").ValueKind);
        var profile = await Json(await client.PostAsJsonAsync("/api/profile/fitness-assessment", new
        {
            userSelectedLevel = "Beginner", answers = new[] { 0, 1, 1, 0, 1, 0, 0 }, shareMeasurements = false
        }));
        Assert.Equal(JsonValueKind.Null, profile.GetProperty("bmi").ValueKind);
        await Json(await client.PostAsJsonAsync("/api/premium/check-ins", new { timeZoneId = Zone,
            consentVersion = "health-check-in-v1", recovery = "Recovered", painOrLimitation = false }));
        await Json(await client.PutAsJsonAsync(SurveyTraining, Step(null, "Granted", "training-v1", new { preferredMinutes = 30 })));
        Assert.True((await Json(await client.GetAsync(route))).GetProperty("trainingPlanReady").GetBoolean());
        var proposal = await Json(await client.PostAsJsonAsync(ProposalPath, new { timeZoneId = Zone, consentVersion = "training-v1", preferredMinutes = 30 }));
        var proposalId = proposal.GetProperty("id").GetGuid();
        var accepted = await Json(await client.PostAsJsonAsync($"{ProposalPath}/{proposalId}/decision", new { decision = "Accept" }));
        var planId = accepted.GetProperty("workoutPlanId").GetGuid();
        var dayIds = await db.CoreCalendarDays.Where(x => x.WorkoutPlanId == planId).OrderBy(x => x.LocalDate).Select(x => x.Id).ToArrayAsync();
        Assert.Equal(28, dayIds.Length);

        var measured = await Json(await client.PutAsJsonAsync(MeasurementsPath, new { heightCm = 170, weightKg = 68 }));
        Assert.Equal(23.5m, measured.GetProperty("bmi").GetDecimal());
        var updated = await Json(await client.GetAsync(route));
        Assert.True(updated.GetProperty("trainingPlanReady").GetBoolean());
        Assert.False(updated.GetProperty("scheduledPlanNeedsReview").GetBoolean());
        Assert.False(updated.GetProperty("nutritionReady").GetBoolean());
        Assert.Equal(68m, updated.GetProperty("existingMeasurements").GetProperty("weightKg").GetDecimal());
        Assert.Equal(1, await db.WorkoutPlans.CountAsync(x => x.UserId == user.Id && x.IsPremium));
        Assert.Equal(dayIds, await db.CoreCalendarDays.Where(x => x.WorkoutPlanId == planId).OrderBy(x => x.LocalDate).Select(x => x.Id).ToArrayAsync());
        var stillAccepted = await Json(await client.GetAsync($"{ProposalPath}/{proposalId}"));
        Assert.Equal(planId, stillAccepted.GetProperty("workoutPlanId").GetGuid());
        Assert.Equal("Accepted", stillAccepted.GetProperty("state").GetString());
        await Json(await client.PostAsJsonAsync("/api/weight-records", new { weightKg = 67.5 }));
        Assert.False((await Json(await client.GetAsync(route))).GetProperty("scheduledPlanNeedsReview").GetBoolean());
    }
}
