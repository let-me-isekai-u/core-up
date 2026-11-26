using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace CoreUp.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class WorkoutIntegrity : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<int>(
                name: "ActiveTrainingSeconds",
                table: "workout_sessions",
                type: "integer",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "Revision",
                table: "workout_sessions",
                type: "uuid",
                nullable: false,
                defaultValue: new Guid("00000000-0000-0000-0000-000000000000"));

            migrationBuilder.AddColumn<Guid>(
                name: "StartRequestId",
                table: "workout_sessions",
                type: "uuid",
                nullable: true);

            migrationBuilder.CreateIndex(
                name: "IX_workout_sessions_UserId_StartRequestId",
                table: "workout_sessions",
                columns: new[] { "UserId", "StartRequestId" },
                unique: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropIndex(
                name: "IX_workout_sessions_UserId_StartRequestId",
                table: "workout_sessions");

            migrationBuilder.DropColumn(
                name: "ActiveTrainingSeconds",
                table: "workout_sessions");

            migrationBuilder.DropColumn(
                name: "Revision",
                table: "workout_sessions");

            migrationBuilder.DropColumn(
                name: "StartRequestId",
                table: "workout_sessions");
        }
    }
}
