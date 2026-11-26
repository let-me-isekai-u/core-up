using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace CoreUp.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class PremiumPlanningAndSandbox : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropCheckConstraint(
                name: "CK_premium_source",
                table: "premium_entitlements");

            migrationBuilder.AddColumn<Guid>(
                name: "ScheduleDayId",
                table: "workout_sessions",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<bool>(
                name: "IsPremium",
                table: "workout_plans",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.CreateTable(
                name: "core_calendar_days",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    WorkoutPlanId = table.Column<Guid>(type: "uuid", nullable: false),
                    LocalDate = table.Column<DateOnly>(type: "date", nullable: false),
                    TimeZoneId = table.Column<string>(type: "character varying(100)", maxLength: 100, nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Kind = table.Column<string>(type: "character varying(16)", maxLength: 16, nullable: false),
                    RescheduledTo = table.Column<DateOnly>(type: "date", nullable: true),
                    IsCurrent = table.Column<bool>(type: "boolean", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_core_calendar_days", x => x.Id);
                    table.ForeignKey(
                        name: "FK_core_calendar_days_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_core_calendar_days_workout_plans_WorkoutPlanId",
                        column: x => x.WorkoutPlanId,
                        principalTable: "workout_plans",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "premium_payment_orders",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    Provider = table.Column<string>(type: "character varying(32)", maxLength: 32, nullable: false),
                    Product = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    Amount = table.Column<long>(type: "bigint", nullable: false),
                    Currency = table.Column<string>(type: "character varying(3)", maxLength: 3, nullable: false),
                    EntitlementDays = table.Column<int>(type: "integer", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    ExpiresAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    State = table.Column<string>(type: "character varying(16)", maxLength: 16, nullable: false),
                    ProviderOrderReference = table.Column<string>(type: "character varying(120)", maxLength: 120, nullable: true),
                    CheckoutUrl = table.Column<string>(type: "character varying(2048)", maxLength: 2048, nullable: true),
                    TransactionReference = table.Column<string>(type: "character varying(120)", maxLength: 120, nullable: true),
                    VerifiedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_premium_payment_orders", x => x.Id);
                    table.ForeignKey(
                        name: "FK_premium_payment_orders_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "weekly_check_ins",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    RecordedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    LocalDate = table.Column<DateOnly>(type: "date", nullable: false),
                    WeekStart = table.Column<DateOnly>(type: "date", nullable: false),
                    TimeZoneId = table.Column<string>(type: "character varying(100)", maxLength: 100, nullable: false),
                    ConsentVersion = table.Column<string>(type: "character varying(24)", maxLength: 24, nullable: false),
                    Source = table.Column<string>(type: "character varying(24)", maxLength: 24, nullable: false),
                    HeightCm = table.Column<decimal>(type: "numeric", nullable: true),
                    WeightKg = table.Column<decimal>(type: "numeric", nullable: true),
                    TargetWeightKg = table.Column<decimal>(type: "numeric", nullable: true),
                    Bmi = table.Column<decimal>(type: "numeric", nullable: true),
                    WaistCm = table.Column<decimal>(type: "numeric", nullable: true),
                    SleepQuality = table.Column<int>(type: "integer", nullable: true),
                    Fatigue = table.Column<int>(type: "integer", nullable: true),
                    Rpe = table.Column<int>(type: "integer", nullable: true),
                    Recovery = table.Column<string>(type: "character varying(16)", maxLength: 16, nullable: true),
                    PainOrLimitation = table.Column<bool>(type: "boolean", nullable: true),
                    AvailabilityMask = table.Column<int>(type: "integer", nullable: true),
                    Notes = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_weekly_check_ins", x => x.Id);
                    table.ForeignKey(
                        name: "FK_weekly_check_ins_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "training_proposals",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    DecidedAtUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    ProfileVersionUtc = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    CheckInId = table.Column<Guid>(type: "uuid", nullable: false),
                    WorkoutPlanId = table.Column<Guid>(type: "uuid", nullable: true),
                    State = table.Column<string>(type: "character varying(16)", maxLength: 16, nullable: false),
                    Snapshot = table.Column<string>(type: "text", nullable: false),
                    BaseAcceptedProposalId = table.Column<Guid>(type: "uuid", nullable: true),
                    EntitlementRevision = table.Column<int>(type: "integer", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_training_proposals", x => x.Id);
                    table.ForeignKey(
                        name: "FK_training_proposals_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_training_proposals_weekly_check_ins_CheckInId",
                        column: x => x.CheckInId,
                        principalTable: "weekly_check_ins",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "FK_training_proposals_workout_plans_WorkoutPlanId",
                        column: x => x.WorkoutPlanId,
                        principalTable: "workout_plans",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateIndex(
                name: "IX_workout_sessions_ScheduleDayId",
                table: "workout_sessions",
                column: "ScheduleDayId",
                unique: true,
                filter: "\"ScheduleDayId\" IS NOT NULL AND \"Status\" <> 'Cancelled'");

            migrationBuilder.AddCheckConstraint(
                name: "CK_premium_source",
                table: "premium_entitlements",
                sql: "\"Source\" IN ('AdminDemoGrant', 'SandboxBankTransfer')");

            migrationBuilder.CreateIndex(
                name: "IX_core_calendar_days_UserId_LocalDate",
                table: "core_calendar_days",
                columns: new[] { "UserId", "LocalDate" },
                unique: true,
                filter: "\"IsCurrent\"");

            migrationBuilder.CreateIndex(
                name: "IX_core_calendar_days_WorkoutPlanId",
                table: "core_calendar_days",
                column: "WorkoutPlanId");

            migrationBuilder.CreateIndex(
                name: "IX_premium_payment_orders_Provider_ProviderOrderReference",
                table: "premium_payment_orders",
                columns: new[] { "Provider", "ProviderOrderReference" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_premium_payment_orders_Provider_TransactionReference",
                table: "premium_payment_orders",
                columns: new[] { "Provider", "TransactionReference" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_premium_payment_orders_UserId",
                table: "premium_payment_orders",
                column: "UserId");

            migrationBuilder.CreateIndex(
                name: "IX_training_proposals_CheckInId",
                table: "training_proposals",
                column: "CheckInId");

            migrationBuilder.CreateIndex(
                name: "IX_training_proposals_UserId_CreatedAtUtc",
                table: "training_proposals",
                columns: new[] { "UserId", "CreatedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_training_proposals_WorkoutPlanId",
                table: "training_proposals",
                column: "WorkoutPlanId");

            migrationBuilder.CreateIndex(
                name: "IX_weekly_check_ins_UserId_WeekStart",
                table: "weekly_check_ins",
                columns: new[] { "UserId", "WeekStart" },
                unique: true);

            migrationBuilder.AddForeignKey(
                name: "FK_workout_sessions_core_calendar_days_ScheduleDayId",
                table: "workout_sessions",
                column: "ScheduleDayId",
                principalTable: "core_calendar_days",
                principalColumn: "Id",
                onDelete: ReferentialAction.Restrict);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropForeignKey(
                name: "FK_workout_sessions_core_calendar_days_ScheduleDayId",
                table: "workout_sessions");

            migrationBuilder.DropTable(
                name: "core_calendar_days");

            migrationBuilder.DropTable(
                name: "premium_payment_orders");

            migrationBuilder.DropTable(
                name: "training_proposals");

            migrationBuilder.DropTable(
                name: "weekly_check_ins");

            migrationBuilder.DropIndex(
                name: "IX_workout_sessions_ScheduleDayId",
                table: "workout_sessions");

            migrationBuilder.DropCheckConstraint(
                name: "CK_premium_source",
                table: "premium_entitlements");

            migrationBuilder.DropColumn(
                name: "ScheduleDayId",
                table: "workout_sessions");

            migrationBuilder.DropColumn(
                name: "IsPremium",
                table: "workout_plans");

            migrationBuilder.AddCheckConstraint(
                name: "CK_premium_source",
                table: "premium_entitlements",
                sql: "\"Source\" = 'AdminDemoGrant'");
        }
    }
}
