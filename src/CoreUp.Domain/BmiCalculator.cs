namespace CoreUp.Domain;

public static class BmiCalculator
{
    public static decimal Calculate(decimal heightCm, decimal weightKg, int decimals = 2)
    {
        if (heightCm <= 0) throw new ArgumentOutOfRangeException(nameof(heightCm));
        if (weightKg <= 0) throw new ArgumentOutOfRangeException(nameof(weightKg));

        var heightM = heightCm / 100m;
        return Math.Round(weightKg / (heightM * heightM), decimals, MidpointRounding.AwayFromZero);
    }

    public static decimal? FromProfileMeasurements(decimal? heightCm, decimal? weightKg, int decimals = 2) =>
        heightCm is >= 100m and <= 250m && weightKg is >= 30m and <= 300m
            ? Calculate(heightCm.Value, weightKg.Value, decimals) : null;

    public static BmiCategory? ClassifyAdult(decimal? bmi, DateOnly? birthDate, DateOnly today) =>
        bmi is decimal value && birthDate is DateOnly birth && birth <= today.AddYears(-18) ? Classify(value) : null;

    public static BmiCategory Classify(decimal bmi) => bmi switch
    {
        < 18.5m => BmiCategory.Underweight,
        < 25m => BmiCategory.Normal,
        < 30m => BmiCategory.Overweight,
        _ => BmiCategory.Obese
    };
}
