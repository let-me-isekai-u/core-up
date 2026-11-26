using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using CoreUp.Domain;
using CoreUp.Infrastructure.Persistence;
using CoreUp.Infrastructure.Premium;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

namespace CoreUp.Tests;

public sealed partial class PostgresCoreCatalogTests
{
    private const string NutritionRoute = "/api/premium/nutrition/guidance";

    [PostgresFact]
    public async Task NutritionBasket_ReturnsVerifiedSourcesAndIllustrativeQuantitiesAndFiltersChoices()
    {
        await using var factory = Factory();
        using var client = factory.CreateClient();
        using var scope = factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<CoreUpDbContext>();
        await db.Database.MigrateAsync();
        await GrantNutritionFixture(client, scope.ServiceProvider, db);

        var defaultRequest = new
        {
            timeZoneId = Zone, consentVersion = NutritionGuidanceService.ConsentVersion, ageYears = 35,
            screening = "NoListedFlags", includeFoodBasket = true, goal = "LoseWeight"
        };
        var result = await Json(await client.PostAsJsonAsync(NutritionRoute, defaultRequest));
        Assert.Equal("NeedsReviewedPolicy", result.GetProperty("status").GetString());
        Assert.Equal(NutritionGuidanceService.RuleVersion, result.GetProperty("ruleVersion").GetString());
        foreach (var field in new[] { "reeEstimateKcalPerDay", "tdeeEstimateKcalPerDay", "energyTargetKcalPerDay" })
            Assert.Equal(JsonValueKind.Null, result.GetProperty(field).ValueKind);
        Assert.False(result.TryGetProperty("macroGrams", out _));
        Assert.Contains(result.GetProperty("missingInputs").EnumerateArray(), x => x.GetString() == "currentWeightKg");
        Assert.Equal("Available", result.GetProperty("foodBasketStatus").GetString());

        var basket = result.GetProperty("foodBasket");
        Assert.Equal("GeneralIllustrativeFoodBasket", basket.GetProperty("mode").GetString());
        Assert.Equal("food-basket-v1", basket.GetProperty("version").GetString());
        Assert.Equal(1, basket.GetProperty("dayNumber").GetInt32());
        Assert.True(basket.GetProperty("illustrativeOnly").GetBoolean());
        Assert.Contains("không phải khẩu phần kê riêng", basket.GetProperty("disclaimer").GetString());
        Assert.Contains("không bảo đảm an toàn dị ứng", basket.GetProperty("disclaimer").GetString());
        var sources = basket.GetProperty("sources").EnumerateArray().Select(x => x.GetString()).ToArray();
        Assert.Contains("https://www.who.int/vietnam/news/fact-sheets/detail/healthy-diet", sources);
        Assert.Contains("https://viendinhduong.vn/vi/proper-nutrition-and-health/muoi-loi-khuyen-dinh-duong/muoi-loi-khuyen-dinh-duong-hop-ly-den-nam-2030-67e955ffd306f8227c02d2c4", sources);
        Assert.Contains("https://pubmed.ncbi.nlm.nih.gov/21804427/", sources);
        var guidance = basket.GetProperty("guidance").EnumerateArray().Select(x => x.GetString()).ToArray();
        Assert.Contains(guidance, x => x!.Contains("400 g rau và trái cây cộng lại", StringComparison.Ordinal));
        Assert.Contains(guidance, x => x!.Contains("dưới 5 g", StringComparison.Ordinal) && x.Contains("toàn bộ chế độ ăn", StringComparison.Ordinal));
        Assert.Contains(guidance, x => x!.Contains("dưới 10% tổng năng lượng", StringComparison.Ordinal) &&
            x.Contains("5% hoặc thấp hơn", StringComparison.Ordinal));
        Assert.DoesNotContain(guidance, x => x!.Contains("50 g", StringComparison.Ordinal));
        Assert.DoesNotContain("kcal", basket.GetRawText(), StringComparison.OrdinalIgnoreCase);

        var ingredients = basket.GetProperty("ingredients").EnumerateArray().ToDictionary(x => x.GetProperty("code").GetString()!);
        Assert.Equal(5, ingredients.Count);
        AssertQuantity(ingredients["rice"], "Dry", 100, 150);
        AssertQuantity(ingredients["lean-pork"], "RawEdiblePortion", 100, 150);
        AssertQuantity(ingredients["fish"], "RawEdiblePortion", 100, 150);
        AssertQuantity(ingredients["bok-choy"], "EdiblePortion", 300, 300);
        AssertQuantity(ingredients["banana"], "EdiblePortion", 200, 200);
        var meals = basket.GetProperty("meals").EnumerateArray().ToArray();
        Assert.Equal(new[] { "Breakfast", "Lunch", "Dinner" }, meals.Select(x => x.GetProperty("slot").GetString()));
        Assert.All(meals.SelectMany(x => x.GetProperty("ingredientCodes").EnumerateArray()),
            code => Assert.Contains(code.GetString()!, ingredients.Keys));
        Assert.Contains("Cơm nấu từ phần gạo", meals[1].GetProperty("description").GetString());

        var filtered = await Json(await client.PostAsJsonAsync(NutritionRoute, new
        {
            defaultRequest.timeZoneId, defaultRequest.consentVersion, defaultRequest.ageYears,
            defaultRequest.screening, defaultRequest.includeFoodBasket, avoidedFoods = new[] { "  CÁ   HỒI  ", "thịt heo", "Chuối" }
        }));
        var filteredBasket = filtered.GetProperty("foodBasket");
        Assert.Equal(new[] { "rice", "chicken", "tofu", "bok-choy", "guava" }, Codes(filteredBasket));
        Assert.DoesNotContain(filteredBasket.GetProperty("substitutions").EnumerateArray(), x =>
            x.GetProperty("alternative").GetProperty("code").GetString() is "fish" or "lean-pork" or "banana");
        Assert.All(filteredBasket.GetProperty("meals").EnumerateArray().SelectMany(x => x.GetProperty("ingredientCodes").EnumerateArray()),
            code => Assert.DoesNotContain(code.GetString(), new[] { "fish", "lean-pork", "banana" }));

        var plant = await Json(await client.PostAsJsonAsync(NutritionRoute, new
        {
            defaultRequest.timeZoneId, defaultRequest.consentVersion, defaultRequest.ageYears,
            defaultRequest.screening, defaultRequest.includeFoodBasket, preference = "PlantBased",
            avoidedFoods = new[] { "đậu nành", "cơm" }
        }));
        var plantBasket = plant.GetProperty("foodBasket");
        Assert.Equal(new[] { "sweet-potato", "mung-beans", "bok-choy", "banana" }, Codes(plantBasket));
        Assert.DoesNotContain(plantBasket.GetProperty("substitutions").EnumerateArray(), x =>
            x.GetProperty("alternative").GetProperty("code").GetString() is "tofu" or "rice" or "chicken" or "lean-pork" or "fish");
        Assert.Equal(JsonValueKind.Null, plantBasket.GetProperty("ingredients")[1].GetProperty("quantity").ValueKind);

        foreach (var avoidances in new[] { new[] { "hạt điều" }, new[] { "đậu" } })
        {
            var unresolved = await Json(await client.PostAsJsonAsync(NutritionRoute, new
            {
                defaultRequest.timeZoneId, defaultRequest.consentVersion, defaultRequest.ageYears,
                defaultRequest.screening, defaultRequest.includeFoodBasket, preference = "PlantBased",
                avoidedFoods = avoidances
            }));
            Assert.Equal("NeedsAvoidanceReview", unresolved.GetProperty("foodBasketStatus").GetString());
            Assert.Equal("NeedsReviewedPolicy", unresolved.GetProperty("status").GetString());
            Assert.False(unresolved.TryGetProperty("foodBasket", out _));
        }
    }

    [PostgresFact]
    public async Task NutritionBasket_RespectsEntitlementConsentAndScopeAndKeepsLegacyResponse()
    {
        await using var factory = Factory();
        using var client = factory.CreateClient();
        using var other = factory.CreateClient();
        using var scope = factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<CoreUpDbContext>();
        await db.Database.MigrateAsync();

        var input = new
        {
            timeZoneId = Zone, consentVersion = NutritionGuidanceService.ConsentVersion, ageYears = 35,
            screening = "NoListedFlags", includeFoodBasket = true
        };
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.PostAsJsonAsync(NutritionRoute, input)).StatusCode);
        await SignInFixture(other, scope.ServiceProvider, db);
        Assert.Equal(HttpStatusCode.Forbidden, (await other.PostAsJsonAsync(NutritionRoute, input)).StatusCode);
        var entitlement = await GrantNutritionFixture(client, scope.ServiceProvider, db);

        foreach (var (consent, screen, age, expected) in new (string?, string?, int?, string)[]
        {
            (null, "NoListedFlags", 35, "InsufficientData"),
            (input.consentVersion, "NoListedFlags", null, "InsufficientData"),
            (input.consentVersion, "Unsure", 35, "NeedsProfessionalReview"),
            (input.consentVersion, "HasListedFlags", 35, "NeedsProfessionalReview"),
            (input.consentVersion, "NoListedFlags", 18, "NeedsProfessionalReview"),
            (input.consentVersion, "NoListedFlags", 79, "NeedsProfessionalReview")
        })
        {
            var response = await Json(await client.PostAsJsonAsync(NutritionRoute, new
            {
                input.timeZoneId, consentVersion = consent, screening = screen, ageYears = age, input.includeFoodBasket
            }));
            Assert.Equal(expected, response.GetProperty("status").GetString());
            Assert.False(response.TryGetProperty("foodBasket", out _));
            Assert.False(response.TryGetProperty("foodBasketStatus", out _));
        }

        foreach (var age in new[] { 19, 78 })
        {
            var eligible = await Json(await client.PostAsJsonAsync(NutritionRoute, new
            {
                input.timeZoneId, input.consentVersion, input.screening, ageYears = age, input.includeFoodBasket
            }));
            Assert.Equal("Available", eligible.GetProperty("foodBasketStatus").GetString());
        }

        var legacy = await Json(await client.PostAsJsonAsync(NutritionRoute, new
        {
            input.timeZoneId, input.consentVersion, input.screening, ageYears = 30,
            heightCm = 170, weightKg = 70, equationBranch = "MaleCoefficient"
        }));
        Assert.Equal(1617.5m, legacy.GetProperty("reeEstimateKcalPerDay").GetDecimal());
        Assert.False(legacy.TryGetProperty("foodBasket", out _));
        Assert.False(legacy.TryGetProperty("foodBasketStatus", out _));

        entitlement.Status = PremiumStatus.Revoked;
        entitlement.RevokedAt = DateTime.UtcNow;
        entitlement.RevocationReason = "Nutrition test fixture";
        await db.SaveChangesAsync();
        Assert.Equal(HttpStatusCode.Forbidden, (await client.PostAsJsonAsync(NutritionRoute, input)).StatusCode);
    }

    private static IEnumerable<string?> Codes(JsonElement basket) =>
        basket.GetProperty("ingredients").EnumerateArray().Select(x => x.GetProperty("code").GetString());

    private static void AssertQuantity(JsonElement ingredient, string basis, int min, int max)
    {
        Assert.Equal(basis, ingredient.GetProperty("basis").GetString());
        var quantity = ingredient.GetProperty("quantity");
        Assert.Equal(min, quantity.GetProperty("minGrams").GetInt32());
        Assert.Equal(max, quantity.GetProperty("maxGrams").GetInt32());
        Assert.Equal(min / 1000m, quantity.GetProperty("minKilograms").GetDecimal());
        Assert.Equal(max / 1000m, quantity.GetProperty("maxKilograms").GetDecimal());
    }

    private static async Task<PremiumEntitlement> GrantNutritionFixture(HttpClient client, IServiceProvider services, CoreUpDbContext db)
    {
        var user = await SignInFixture(client, services, db);
        var now = DateTime.UtcNow;
        var entitlement = new PremiumEntitlement
        {
            Id = Guid.NewGuid(), UserId = user.Id, GrantedAt = now, CreatedAt = now, UpdatedAt = now, Revision = 1
        };
        db.PremiumEntitlements.Add(entitlement);
        await db.SaveChangesAsync();
        return entitlement;
    }
}
