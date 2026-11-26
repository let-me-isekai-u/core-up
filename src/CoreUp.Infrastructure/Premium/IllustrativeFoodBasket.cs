using System.Globalization;
using System.Text;
using CoreUp.Domain;

namespace CoreUp.Infrastructure.Premium;

public enum FoodBasketStatus { Available, NeedsAvoidanceReview }
public enum FoodPortionBasis { Dry, RawEdiblePortion, EdiblePortion }
public enum IllustrativeMealSlot { Breakfast, Lunch, Dinner }

public sealed record FoodQuantity(int MinGrams, int MaxGrams)
{
    public decimal MinKilograms => MinGrams / 1000m;
    public decimal MaxKilograms => MaxGrams / 1000m;
}

public sealed record IllustrativeFood(string Code, string Name, FoodPortionBasis Basis, FoodQuantity? Quantity);
public sealed record IllustrativeMeal(IllustrativeMealSlot Slot, string Description, IReadOnlyList<string> IngredientCodes);
public sealed record FoodSubstitution(string ReplaceIngredientCode, IllustrativeFood Alternative);

public sealed record GeneralIllustrativeFoodBasket(
    string Mode, string Version, int DayNumber, bool IllustrativeOnly, string Disclaimer,
    IReadOnlyList<IllustrativeFood> Ingredients, IReadOnlyList<IllustrativeMeal> Meals,
    IReadOnlyList<FoodSubstitution> Substitutions, IReadOnlyList<string> Guidance, IReadOnlyList<string> Sources);

internal static class IllustrativeFoodBasket
{
    public const string WhoSource = "https://www.who.int/vietnam/news/fact-sheets/detail/healthy-diet";
    public const string VietnamNutritionSource = "https://viendinhduong.vn/vi/proper-nutrition-and-health/muoi-loi-khuyen-dinh-duong/muoi-loi-khuyen-dinh-duong-hop-ly-den-nam-2030-67e955ffd306f8227c02d2c4";
    public const string PlantNutritionSource = "https://viendinhduong.vn/vi/article/tin-tuc/dinh-duong-hop-ly-tu-thuc-pham-nguon-goc-thuc-vat-6b001c33a9fd2be0e708a783";
    public const string CoreResearchSource = "https://pubmed.ncbi.nlm.nih.gov/21804427/";

    private sealed record Candidate(IllustrativeFood Food, params string[] AvoidanceAliases);

    private static readonly Candidate[] Starches =
    [
        new(new("rice", "Gạo", FoodPortionBasis.Dry, new(100, 150)), "gao", "gao kho", "com", "chao", "rice"),
        new(new("sweet-potato", "Khoai lang", FoodPortionBasis.RawEdiblePortion, null), "khoai lang", "sweet potato", "khoai cu")
    ];

    private static readonly Candidate[] Vegetables =
    [
        new(new("bok-choy", "Cải thìa", FoodPortionBasis.EdiblePortion, new(300, 300)), "cai thia", "cai chip", "bok choy", "rau cai", "rau", "vegetables"),
        new(new("winter-melon", "Bí đao", FoodPortionBasis.EdiblePortion, new(300, 300)), "bi dao", "bi xanh", "winter melon", "rau", "vegetables")
    ];

    private static readonly Candidate[] Fruits =
    [
        new(new("banana", "Chuối", FoodPortionBasis.EdiblePortion, new(200, 200)), "chuoi", "banana", "qua", "trai cay", "fruit"),
        new(new("guava", "Ổi", FoodPortionBasis.EdiblePortion, new(200, 200)), "oi", "guava", "qua", "trai cay", "fruit")
    ];

    private static readonly Candidate[] AnimalProteins =
    [
        new(new("lean-pork", "Thịt lợn nạc", FoodPortionBasis.RawEdiblePortion, new(100, 150)),
            "thit lon", "thit lon nac", "thit heo", "thit heo nac", "lon", "heo", "pork", "thit do", "red meat", "meat", "thit"),
        new(new("fish", "Cá", FoodPortionBasis.RawEdiblePortion, new(100, 150)),
            "ca", "ca hoi", "ca thu", "ca ngu", "ca ro phi", "fish", "salmon", "tuna", "seafood", "hai san"),
        new(new("chicken", "Thịt gà", FoodPortionBasis.RawEdiblePortion, null),
            "ga", "thit ga", "chicken", "gia cam", "poultry", "meat", "thit")
    ];

    private static readonly Candidate[] PlantProteins =
    [
        new(new("tofu", "Đậu phụ", FoodPortionBasis.EdiblePortion, null),
            "dau phu", "dau hu", "tofu", "dau nanh", "dau tuong", "soy", "soya", "soybean", "dau", "legumes"),
        new(new("mung-beans", "Đậu xanh", FoodPortionBasis.Dry, null),
            "dau xanh", "mung beans", "dau", "legumes")
    ];

    private static readonly HashSet<string> KnownAvoidances = Starches.Concat(Vegetables).Concat(Fruits)
        .Concat(AnimalProteins).Concat(PlantProteins).SelectMany(x => x.AvoidanceAliases)
        .ToHashSet(StringComparer.Ordinal);

    internal static GeneralIllustrativeFoodBasket? Create(FoodPreference? preference, FitnessGoal? goal, string[]? avoidedFoods)
    {
        var avoided = (avoidedFoods ?? []).Select(Normalize).ToHashSet(StringComparer.Ordinal);
        // Unmapped restrictions are not assumed to be absent from a meal or its preparation.
        if (!avoided.IsSubsetOf(KnownAvoidances)) return null;

        var starches = Allowed(Starches, avoided);
        var vegetables = Allowed(Vegetables, avoided);
        var fruits = Allowed(Fruits, avoided);
        var proteins = Allowed(preference == FoodPreference.PlantBased ? PlantProteins : AnimalProteins.Concat(PlantProteins), avoided);
        if (starches.Length == 0 || vegetables.Length == 0 || fruits.Length == 0 || proteins.Length == 0) return null;

        var starch = starches[0];
        var vegetable = vegetables[0];
        var fruit = fruits[0];
        var lunchProtein = proteins[0];
        var dinnerProtein = proteins.Length > 1 ? proteins[1] : lunchProtein;
        var breakfast = starch.Code == "rice"
            ? $"Cháo nấu từ phần gạo của ngày, dùng cùng {fruit.Name.ToLowerInvariant()} nguyên quả."
            : $"Khoai lang hấp, dùng cùng {fruit.Name.ToLowerInvariant()} nguyên quả.";
        IllustrativeMeal[] meals =
        [
            new(IllustrativeMealSlot.Breakfast, breakfast, [starch.Code, fruit.Code]),
            MainMeal(IllustrativeMealSlot.Lunch, starch, lunchProtein, vegetable),
            MainMeal(IllustrativeMealSlot.Dinner, starch, dinnerProtein, vegetable)
        ];

        var ingredients = new[] { starch, lunchProtein, dinnerProtein, vegetable, fruit }.DistinctBy(x => x.Code).ToArray();
        var unusedProteins = proteins.Skip(2).ToArray();
        var substitutes = starches.Skip(1).Select(x => new FoodSubstitution(starch.Code, x))
            .Concat(vegetables.Skip(1).Select(x => new FoodSubstitution(vegetable.Code, x)))
            .Concat(fruits.Skip(1).Select(x => new FoodSubstitution(fruit.Code, x)))
            .Concat(ingredients.Where(x => x.Code == lunchProtein.Code || x.Code == dinnerProtein.Code)
                .SelectMany(selected => unusedProteins.Select(x => new FoodSubstitution(selected.Code, x)))).ToArray();

        var guidance = new List<string>
        {
            "WHO khuyến nghị người trên 10 tuổi hướng đến ít nhất 400 g rau và trái cây cộng lại mỗi ngày.",
            "Người trưởng thành nên dùng dưới 5 g muối mỗi ngày, tính cả gia vị, nước chấm và thực phẩm chế biến trong toàn bộ chế độ ăn.",
            "WHO khuyến nghị đường tự do dưới 10% tổng năng lượng; mức 5% hoặc thấp hơn có thể đem lại thêm lợi ích. Ưu tiên nước không đường thay nước ngọt và dùng quả nguyên.",
            "Ưu tiên hấp, luộc hoặc nấu chín kỹ; hạn chế món chiên rán. Duy trì bữa ăn đều cả ngày tập lẫn ngày nghỉ.",
            "Lượng ghi cho cả ngày. Chọn một nguyên liệu thay thế cho nguyên liệu tương ứng và cân lại theo dạng ghi trên nguyên liệu mới.",
            "Khi có dị ứng, kiểm tra nhãn, nước chấm, thành phần phụ và nguy cơ nhiễm chéo trước khi dùng."
        };
        var sources = new List<string> { VietnamNutritionSource, WhoSource };
        if (preference == FoodPreference.PlantBased) sources.Add(PlantNutritionSource);
        if (goal == FitnessGoal.LoseWeight)
        {
            guidance.Add("Theo dõi mục tiêu giảm mỡ toàn thân qua thói quen ăn uống và vận động bền vững. Tập Core riêng lẻ chưa chứng minh giảm mỡ tại chỗ.");
            sources.Add(CoreResearchSource);
        }
        if (goal == FitnessGoal.BuildMuscle)
            guidance.Add("Chọn nguồn đạm đa dạng và phân bố phù hợp trong các bữa để hỗ trợ tập luyện đều đặn.");

        return new(nameof(GeneralIllustrativeFoodBasket), "food-basket-v1", 1, true,
            "Đây là ví dụ nguyên liệu cho một ngày. Lượng mẫu không phải khẩu phần kê riêng, không xác nhận đủ năng lượng hoặc dưỡng chất và không bảo đảm an toàn dị ứng.",
            ingredients, meals, substitutes, guidance, sources);
    }

    private static IllustrativeMeal MainMeal(IllustrativeMealSlot slot, IllustrativeFood starch,
        IllustrativeFood protein, IllustrativeFood vegetable)
    {
        var cookedStarch = starch.Code == "rice" ? "Cơm nấu từ phần gạo của ngày" : "Khoai lang hấp";
        var description = $"{cookedStarch}, {protein.Name.ToLowerInvariant()} nấu chín kỹ và {vegetable.Name.ToLowerInvariant()} luộc.";
        return new(slot, description, [starch.Code, protein.Code, vegetable.Code]);
    }

    private static IllustrativeFood[] Allowed(IEnumerable<Candidate> options, HashSet<string> avoided) =>
        options.Where(x => !x.AvoidanceAliases.Any(avoided.Contains)).Select(x => x.Food).ToArray();

    private static string Normalize(string text)
    {
        var decomposed = text.Trim().ToLowerInvariant().Replace('đ', 'd').Normalize(NormalizationForm.FormD);
        var plain = new string(decomposed.Where(x => CharUnicodeInfo.GetUnicodeCategory(x) != UnicodeCategory.NonSpacingMark).ToArray());
        return string.Join(' ', plain.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));
    }
}
