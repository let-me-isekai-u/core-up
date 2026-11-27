using System.ComponentModel.DataAnnotations;
using System.Text.Json.Serialization;
using CoreUp.Application;
using CoreUp.Domain;
using CoreUp.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace CoreUp.Infrastructure.Premium;

public enum NutritionScreening { Unsure, NoListedFlags, HasListedFlags }
public enum EquationBranch { MaleCoefficient, FemaleCoefficient }
public enum NutritionActivity { MostlySeated, RegularMovement, PhysicallyDemanding }
public enum FoodPreference { NoPreference, PlantBased }

public sealed class NutritionGuidanceRequest
{
    [Required, StringLength(100)] public string TimeZoneId { get; init; } = "";
    [StringLength(24)] public string? ConsentVersion { get; init; }
    public NutritionScreening? Screening { get; init; }
    public EquationBranch? EquationBranch { get; init; }
    public NutritionActivity? ActivityBeyondCore { get; init; }
    public FoodPreference? Preference { get; init; }
    public FitnessGoal? Goal { get; init; }
    [Range(18, 120)] public int? AgeYears { get; init; }
    [Range(100, 250)] public decimal? HeightCm { get; init; }
    [Range(30, 300)] public decimal? WeightKg { get; init; }
    [MaxLength(12)] public string[]? AvoidedFoods { get; init; }
    public bool IncludeFoodBasket { get; init; }
}

public sealed record NutritionGuidanceResponse(string Status, string RuleVersion, FitnessGoal? Goal,
    decimal? ReeEstimateKcalPerDay, decimal? TdeeEstimateKcalPerDay, decimal? EnergyTargetKcalPerDay,
    IReadOnlyList<string> Guidance, IReadOnlyList<string> MissingInputs,
    IReadOnlyList<string> Limits, IReadOnlyList<string> Sources)
{
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public FoodBasketStatus? FoodBasketStatus { get; init; }

    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public GeneralIllustrativeFoodBasket? FoodBasket { get; init; }
}

public sealed class NutritionGuidanceService(CoreUpDbContext db, TimeProvider clock)
{
    public const string ConsentVersion = "nutrition-v1";
    public const string RuleVersion = "nutrition-general-ree-v1";
    private static readonly string[] Sources =
    [
        "https://pubmed.ncbi.nlm.nih.gov/2305711/", "https://doi.org/10.17226/10490",
        "https://www.who.int/news-room/fact-sheets/detail/healthy-diet"
    ];

    public async Task<NutritionGuidanceResponse> GetAsync(Guid userId, NutritionGuidanceRequest request, CancellationToken ct)
    {
        var now = clock.GetUtcNow().UtcDateTime;
        await PremiumAccess.RequireAsync(db, userId, now, ct);
        var zone = CoreLocalCalendar.Zone(request.TimeZoneId);
        Validate(request);
        if (await db.SurveyDrafts.AnyAsync(x => x.UserId == userId && x.Section == SurveySection.Nutrition &&
            x.Consent == SurveyConsent.Declined, ct))
            return Reply("InsufficientData", null, null, [], ["nutritionConsent"], []);
        var profile = await db.UserProfiles.AsNoTracking().SingleOrDefaultAsync(x => x.UserId == userId, ct);
        return Evaluate(request, profile, CoreLocalCalendar.LocalDate(now, zone));
    }

    internal static void Validate(NutritionGuidanceRequest request)
    {
        if (!Validator.TryValidateObject(request, new(request), null, true) ||
            !ValidEnum(request.Screening) || !ValidEnum(request.EquationBranch) || !ValidEnum(request.ActivityBeyondCore) ||
            !ValidEnum(request.Preference) || !ValidEnum(request.Goal) ||
            request.AvoidedFoods?.Any(x => string.IsNullOrWhiteSpace(x) || x.Length > 80) == true)
            throw new AppException(400, "Kiểm tra đơn vị cm, kg và các trường dinh dưỡng.");
    }

    internal static NutritionGuidanceResponse Evaluate(NutritionGuidanceRequest request, UserProfile? profile, DateOnly today)
    {
        if (request.ConsentVersion != ConsentVersion)
            return Reply("InsufficientData", null, null, [], ["nutritionConsent"], []);
        if (request.Screening != NutritionScreening.NoListedFlags)
            return Reply("NeedsProfessionalReview", null, null, [], request.Screening is null or NutritionScreening.Unsure ? ["screening"] : [],
                ["Hãy trao đổi với chuyên viên phù hợp về hướng dẫn dinh dưỡng cá nhân."]);

        int? age = request.AgeYears;
        if (age is null && profile?.DateOfBirth is DateOnly birthDate && birthDate <= today)
        {
            age = today.Year - birthDate.Year;
            if (birthDate.AddYears(age.Value) > today) age--;
        }
        if (age is null)
            return Reply("InsufficientData", null, null, [], ["ageYears"], []);
        if (age is < 19 or > 78)
            return Reply("NeedsProfessionalReview", null, null, [], [], ["Phạm vi xem xét tự động là 19–78 tuổi."]);

        var goal = request.Goal ?? profile?.Goal;
        var guidance = new List<string>
        {
            "Duy trì bữa ăn đều vào ngày tập và ngày nghỉ. Ưu tiên đa dạng rau quả, ngũ cốc nguyên hạt và nhóm giàu đạm phù hợp với bạn.",
            "Chọn thực phẩm và kiểm tra thành phần theo các dị ứng hoặc món cần tránh của bạn."
        };
        if (request.Preference == FoodPreference.PlantBased)
            guidance.Add("Chọn đa dạng nguồn đạm thực vật bạn dung nạp được; cân nhắc tư vấn dinh dưỡng nếu loại bỏ nhiều nhóm thực phẩm.");
        if (goal == FitnessGoal.LoseWeight)
            guidance.Add("Ưu tiên thói quen ăn uống có thể duy trì và theo dõi xu hướng theo thời gian.");
        if (goal == FitnessGoal.BuildMuscle)
            guidance.Add("Bố trí nguồn đạm phù hợp trong các bữa chính để hỗ trợ tập luyện đều đặn.");
        var missing = new List<string>();
        if (request.HeightCm is null) missing.Add("currentHeightCm");
        if (request.WeightKg is null) missing.Add("currentWeightKg");
        if (request.EquationBranch is null) missing.Add("equationBranch");
        if (request.ActivityBeyondCore is null) missing.Add("activityBeyondCore");
        decimal? ree = request.HeightCm is decimal height && request.WeightKg is decimal weight &&
            request.EquationBranch is EquationBranch branch
            ? decimal.Round(10m * weight + 6.25m * height - 5m * age.Value +
                (branch == EquationBranch.MaleCoefficient ? 5m : -161m), 1) : null;
        if (ree <= 0) ree = null;
        var response = Reply("NeedsReviewedPolicy", goal, ree, guidance, missing,
            ["REE là ước tính năng lượng lúc nghỉ. Core-Up chưa có bảng hệ số hoạt động và policy mục tiêu định lượng được duyệt.",
             "Chỉ sử dụng số đo hiện tại do bạn cung cấp cho REE. Các món quen thuộc và khẩu phần cần thông tin thành phần đáng tin cậy."]);
        if (!request.IncludeFoodBasket) return response;

        var basket = IllustrativeFoodBasket.Create(request.Preference, goal, request.AvoidedFoods);
        return response with
        {
            FoodBasket = basket,
            Limits = basket is null
                ? [..response.Limits, "Giỏ minh họa chưa có lựa chọn phù hợp với toàn bộ thực phẩm cần tránh. Hãy kiểm tra thành phần và chọn thực phẩm phù hợp với bạn."]
                : response.Limits,
            FoodBasketStatus = basket is null ? FoodBasketStatus.NeedsAvoidanceReview : FoodBasketStatus.Available
        };
    }

    private static bool ValidEnum<T>(T? value) where T : struct, Enum => !value.HasValue || Enum.IsDefined(value.Value);
    private static NutritionGuidanceResponse Reply(string status, FitnessGoal? goal, decimal? ree,
        IReadOnlyList<string> guidance, IReadOnlyList<string> missing, IReadOnlyList<string> limits) =>
        new(status, RuleVersion, goal, ree, null, null, guidance, missing, limits, Sources);
}
