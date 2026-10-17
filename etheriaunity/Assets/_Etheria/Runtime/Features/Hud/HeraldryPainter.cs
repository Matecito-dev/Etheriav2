using System;
using Etheria.Runtime.Models;
using UnityEngine;
using UnityEngine.UIElements;

namespace Etheria.Runtime.Features.Hud
{
    /// <summary>Draws the account's saved heraldic shield as scalable vector geometry in the HUD.</summary>
    public static class HeraldryPainter
    {
        private const float CanvasWidth = 128f;
        private const float CanvasHeight = 144f;
        private static readonly Color Parchment = new Color(0.97f, 0.91f, 0.75f, 1f);
        private static readonly Color Gold = new Color(0.84f, 0.71f, 0.43f, 1f);

        public static void Bind(VisualElement target, PlayerHeraldryDto config)
        {
            if (target == null) return;
            if (target.userData is Action<MeshGenerationContext> previous)
                target.generateVisualContent -= previous;
            var captured = Normalize(config);
            Action<MeshGenerationContext> draw = context => Draw(context, target.contentRect, captured);
            target.userData = draw;
            target.generateVisualContent += draw;
            target.MarkDirtyRepaint();
        }

        private static void Draw(MeshGenerationContext context, Rect rect, PlayerHeraldryDto config)
        {
            if (rect.width < 1f || rect.height < 1f) return;
            var uniformScale = Mathf.Min(rect.width / CanvasWidth, rect.height / CanvasHeight);
            var sx = uniformScale;
            var sy = uniformScale;
            var ox = rect.x + (rect.width - CanvasWidth * uniformScale) * 0.5f;
            var oy = rect.y + (rect.height - CanvasHeight * uniformScale) * 0.5f;
            var painter = context.painter2D;
            var primary = ParseColor(config.primaryColor, new Color(0.14f, 0.28f, 0.18f, 1f));
            var secondary = ParseColor(config.secondaryColor, new Color(0.75f, 0.58f, 0.25f, 1f));
            var shield = ShieldPoints(config.shape);

            DrawPolygon(painter, shield, ox, oy, sx, sy, primary);
            DrawPattern(painter, config.pattern, ox, oy, sx, sy, secondary);
            DrawSymbol(painter, config.symbol, ox, oy, sx, sy);
            StrokePolygon(painter, shield, ox, oy, sx, sy, Gold, 3.8f * uniformScale);
            var inner = new[] { new Vector2(25, 16), new Vector2(103, 16), new Vector2(98, 73), new Vector2(91, 96), new Vector2(64, 119), new Vector2(37, 96), new Vector2(30, 73) };
            StrokePolygon(painter, inner, ox, oy, sx, sy, new Color(1f, 0.9f, 0.68f, 0.72f), 1.2f * uniformScale);
        }

        private static Vector2[] ShieldPoints(string shape)
        {
            switch ((shape ?? "heater").ToLowerInvariant())
            {
                case "banner":
                    return new[] { new Vector2(17, 8), new Vector2(111, 8), new Vector2(111, 103), new Vector2(64, 137), new Vector2(17, 103) };
                case "kite":
                    return new[] { new Vector2(18, 9), new Vector2(110, 9), new Vector2(102, 74), new Vector2(64, 137), new Vector2(26, 74) };
                case "round":
                    var points = new Vector2[20];
                    for (var i = 0; i < points.Length; i++)
                    {
                        var angle = Mathf.PI * 2f * i / points.Length - Mathf.PI * 0.5f;
                        points[i] = new Vector2(64f + Mathf.Cos(angle) * 52f, 69f + Mathf.Sin(angle) * 62f);
                    }
                    return points;
                default:
                    return new[] { new Vector2(16, 11), new Vector2(112, 11), new Vector2(107, 72), new Vector2(99, 96), new Vector2(64, 137), new Vector2(29, 96), new Vector2(21, 72) };
            }
        }

        private static void DrawPattern(Painter2D painter, string pattern, float ox, float oy, float sx, float sy, Color color)
        {
            switch ((pattern ?? "solid").ToLowerInvariant())
            {
                case "perpale":
                    DrawPolygon(painter, new[] { new Vector2(21, 12), new Vector2(64, 12), new Vector2(64, 130), new Vector2(34, 99), new Vector2(25, 72) }, ox, oy, sx, sy, color);
                    break;
                case "perfess":
                    DrawPolygon(painter, new[] { new Vector2(18, 13), new Vector2(110, 13), new Vector2(106, 67), new Vector2(22, 67) }, ox, oy, sx, sy, color);
                    break;
                case "quartered":
                    DrawPolygon(painter, new[] { new Vector2(22, 15), new Vector2(64, 15), new Vector2(64, 69), new Vector2(23, 69) }, ox, oy, sx, sy, color);
                    DrawPolygon(painter, new[] { new Vector2(64, 70), new Vector2(105, 70), new Vector2(98, 96), new Vector2(64, 129) }, ox, oy, sx, sy, color);
                    break;
                case "chevron":
                    DrawPolygon(painter, new[] { new Vector2(22, 46), new Vector2(64, 70), new Vector2(106, 46), new Vector2(103, 68), new Vector2(64, 92), new Vector2(25, 68) }, ox, oy, sx, sy, color);
                    break;
                case "diagonal":
                    DrawPolygon(painter, new[] { new Vector2(24, 82), new Vector2(24, 63), new Vector2(88, 13), new Vector2(106, 17), new Vector2(105, 36), new Vector2(40, 89) }, ox, oy, sx, sy, color);
                    break;
            }
        }

        private static void DrawSymbol(Painter2D painter, string symbol, float ox, float oy, float sx, float sy)
        {
            switch ((symbol ?? "eagle").ToLowerInvariant())
            {
                case "wolf":
                    DrawPolygon(painter, new[] { new Vector2(43, 42), new Vector2(31, 28), new Vector2(36, 57), new Vector2(30, 75), new Vector2(48, 70), new Vector2(57, 91), new Vector2(67, 81), new Vector2(81, 84), new Vector2(94, 67), new Vector2(89, 47), new Vector2(72, 35), new Vector2(59, 46) }, ox, oy, sx, sy, Parchment);
                    DrawPolygon(painter, new[] { new Vector2(75, 55), new Vector2(87, 58), new Vector2(77, 64) }, ox, oy, sx, sy, primaryDark());
                    break;
                case "dragon":
                    DrawPolygon(painter, new[] { new Vector2(87, 39), new Vector2(72, 32), new Vector2(55, 37), new Vector2(43, 49), new Vector2(55, 55), new Vector2(47, 65), new Vector2(64, 63), new Vector2(75, 72), new Vector2(73, 93), new Vector2(84, 78), new Vector2(99, 70), new Vector2(105, 58), new Vector2(87, 54), new Vector2(101, 45) }, ox, oy, sx, sy, Parchment);
                    DrawPolygon(painter, new[] { new Vector2(59, 45), new Vector2(40, 30), new Vector2(47, 52) }, ox, oy, sx, sy, Gold);
                    break;
                case "castle":
                    DrawPolygon(painter, new[] { new Vector2(34, 79), new Vector2(34, 48), new Vector2(47, 48), new Vector2(47, 34), new Vector2(61, 34), new Vector2(61, 48), new Vector2(68, 48), new Vector2(68, 34), new Vector2(82, 34), new Vector2(82, 48), new Vector2(95, 48), new Vector2(95, 79) }, ox, oy, sx, sy, Parchment);
                    DrawPolygon(painter, new[] { new Vector2(56, 65), new Vector2(72, 65), new Vector2(72, 82), new Vector2(56, 82) }, ox, oy, sx, sy, Gold);
                    break;
                case "sword":
                    DrawPolygon(painter, new[] { new Vector2(64, 27), new Vector2(76, 57), new Vector2(64, 70), new Vector2(52, 57) }, ox, oy, sx, sy, Parchment);
                    DrawPolygon(painter, new[] { new Vector2(60, 67), new Vector2(68, 67), new Vector2(68, 91), new Vector2(60, 91) }, ox, oy, sx, sy, Gold);
                    DrawPolygon(painter, new[] { new Vector2(45, 87), new Vector2(83, 87), new Vector2(83, 94), new Vector2(45, 94) }, ox, oy, sx, sy, Parchment);
                    break;
                case "crown":
                    DrawPolygon(painter, new[] { new Vector2(36, 54), new Vector2(51, 66), new Vector2(64, 42), new Vector2(77, 66), new Vector2(92, 54), new Vector2(87, 85), new Vector2(41, 85) }, ox, oy, sx, sy, Parchment);
                    DrawPolygon(painter, new[] { new Vector2(41, 88), new Vector2(87, 88), new Vector2(87, 96), new Vector2(41, 96) }, ox, oy, sx, sy, Gold);
                    break;
                case "axe":
                    DrawPolygon(painter, new[] { new Vector2(60, 38), new Vector2(68, 38), new Vector2(68, 101), new Vector2(60, 101) }, ox, oy, sx, sy, Gold);
                    DrawPolygon(painter, new[] { new Vector2(68, 42), new Vector2(91, 42), new Vector2(101, 54), new Vector2(99, 70), new Vector2(87, 78), new Vector2(68, 75) }, ox, oy, sx, sy, Parchment);
                    break;
                case "tree":
                    DrawPolygon(painter, new[] { new Vector2(64, 31), new Vector2(89, 59), new Vector2(77, 59), new Vector2(98, 81), new Vector2(70, 81), new Vector2(70, 96), new Vector2(83, 96), new Vector2(83, 103), new Vector2(45, 103), new Vector2(45, 96), new Vector2(58, 96), new Vector2(58, 81), new Vector2(30, 81), new Vector2(51, 59), new Vector2(39, 59) }, ox, oy, sx, sy, Parchment);
                    break;
                case "star":
                    var star = new Vector2[10];
                    for (var i = 0; i < star.Length; i++)
                    {
                        var angle = -Mathf.PI * 0.5f + i * Mathf.PI / 5f;
                        var radius = i % 2 == 0 ? 31f : 14f;
                        star[i] = new Vector2(64f + Mathf.Cos(angle) * radius, 65f + Mathf.Sin(angle) * radius);
                    }
                    DrawPolygon(painter, star, ox, oy, sx, sy, Parchment);
                    break;
                default: // Eagle: spread wings, body and head, using the account's configured heraldry symbol.
                    DrawPolygon(painter, new[] { new Vector2(64, 51), new Vector2(53, 38), new Vector2(17, 25), new Vector2(32, 49), new Vector2(17, 57), new Vector2(46, 63), new Vector2(64, 83), new Vector2(82, 63), new Vector2(111, 57), new Vector2(96, 49), new Vector2(111, 25), new Vector2(75, 38) }, ox, oy, sx, sy, Parchment);
                    DrawPolygon(painter, new[] { new Vector2(64, 42), new Vector2(74, 34), new Vector2(71, 51), new Vector2(64, 58), new Vector2(57, 51), new Vector2(54, 34) }, ox, oy, sx, sy, Gold);
                    break;
            }
        }

        private static Color primaryDark() => new Color(0.10f, 0.15f, 0.14f, 1f);

        private static void DrawPolygon(Painter2D painter, Vector2[] points, float ox, float oy, float sx, float sy, Color color)
        {
            if (points == null || points.Length < 3) return;
            painter.BeginPath();
            painter.MoveTo(Map(points[0], ox, oy, sx, sy));
            for (var i = 1; i < points.Length; i++) painter.LineTo(Map(points[i], ox, oy, sx, sy));
            painter.ClosePath();
            painter.fillColor = color;
            painter.Fill();
        }

        private static void StrokePolygon(Painter2D painter, Vector2[] points, float ox, float oy, float sx, float sy, Color color, float lineWidth)
        {
            if (points == null || points.Length < 3) return;
            painter.BeginPath();
            painter.MoveTo(Map(points[0], ox, oy, sx, sy));
            for (var i = 1; i < points.Length; i++) painter.LineTo(Map(points[i], ox, oy, sx, sy));
            painter.ClosePath();
            painter.strokeColor = color;
            painter.lineWidth = Mathf.Max(0.65f, lineWidth);
            painter.Stroke();
        }

        private static Vector2 Map(Vector2 point, float ox, float oy, float sx, float sy) => new Vector2(ox + point.x * sx, oy + point.y * sy);

        private static PlayerHeraldryDto Normalize(PlayerHeraldryDto config)
        {
            if (config == null) return new PlayerHeraldryDto { shape = "heater", pattern = "quartered", symbol = "eagle", primaryColor = "#173F66", secondaryColor = "#BE9A42" };
            return new PlayerHeraldryDto
            {
                shape = string.IsNullOrWhiteSpace(config.shape) ? "heater" : config.shape,
                pattern = string.IsNullOrWhiteSpace(config.pattern) ? "solid" : config.pattern,
                symbol = string.IsNullOrWhiteSpace(config.symbol) ? "eagle" : config.symbol,
                primaryColor = string.IsNullOrWhiteSpace(config.primaryColor) ? "#24472e" : config.primaryColor,
                secondaryColor = string.IsNullOrWhiteSpace(config.secondaryColor) ? "#be9a42" : config.secondaryColor,
            };
        }

        private static Color ParseColor(string value, Color fallback) => ColorUtility.TryParseHtmlString(value, out var color) ? color : fallback;
    }
}
