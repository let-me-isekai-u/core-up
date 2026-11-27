using CoreUp.Domain;

namespace CoreUp.Tests;

public sealed class BmiCalculatorTests
{
    [Fact]
    public void ProfileBmiUsesValidCurrentMeasurementsAndRoundsDirectly()
    {
        Assert.Null(BmiCalculator.FromProfileMeasurements(null, 80m, 1));
        Assert.Null(BmiCalculator.FromProfileMeasurements(180m, null, 1));
        Assert.Null(BmiCalculator.FromProfileMeasurements(1.8m, 80m, 1));
        Assert.Equal(24.7m, BmiCalculator.FromProfileMeasurements(180m, 80m, 1));
        Assert.Equal(22.1m, BmiCalculator.FromProfileMeasurements(200m, 88.59m, 1));
        Assert.Equal(22.2m, BmiCalculator.FromProfileMeasurements(200m, 88.6m, 1));
    }

    [Fact]
    public void AdultCategoryRequiresKnownAdultAge()
    {
        var today = new DateOnly(2026, 11, 27);
        Assert.Null(BmiCalculator.ClassifyAdult(25m, null, today));
        Assert.Null(BmiCalculator.ClassifyAdult(25m, new DateOnly(2008, 11, 28), today));
        Assert.Equal(BmiCategory.Overweight, BmiCalculator.ClassifyAdult(25m, new DateOnly(2008, 11, 27), today));
    }

    [Fact]
    public void Calculate_82KgAnd170Cm_ReturnsOverweightBmi()
    {
        var bmi = BmiCalculator.Calculate(170m, 82m);
        Assert.Equal(28.37m, bmi);
        Assert.Equal(BmiCategory.Overweight, BmiCalculator.Classify(bmi));
    }

    [Theory]
    [InlineData(18.49, BmiCategory.Underweight)]
    [InlineData(18.5, BmiCategory.Normal)]
    [InlineData(24.99, BmiCategory.Normal)]
    [InlineData(25, BmiCategory.Overweight)]
    [InlineData(29.99, BmiCategory.Overweight)]
    [InlineData(30, BmiCategory.Obese)]
    public void Classify_UsesExpectedBoundaries(double value, BmiCategory expected) =>
        Assert.Equal(expected, BmiCalculator.Classify((decimal)value));
}
