/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/* Draws the desktop's cursor theme.  The shapes are distance functions on a
 * 24 unit grid rather than bitmaps, so that every nominal size is drawn sharp:
 * applications ask for 24 pixels times the scale factor, and libXcursor only
 * picks among the sizes a file holds. */

#include <X11/Xcursor/Xcursor.h>
#include <errno.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define GRID 24.0
#define BALL_FRAMES 24
#define BALL_DELAY_MS 40
#define COUNT(a) ((int)(sizeof(a) / sizeof((a)[0])))

static const int sizes[] = { 24, 30, 32, 36, 42, 48, 60, 72, 96 };

static const double PI = 3.14159265358979323846;

typedef struct { double x, y; } Point;
typedef struct { double r, g, b, a; } Color;   /* premultiplied */

/* Initializer lists as well as variables: a static initializer must not read
 * another variable, which older compilers enforce. */
#define BLACK { 0.0, 0.0, 0.0, 1.0 }
#define WHITE { 1.0, 1.0, 1.0, 1.0 }
#define GREEN { 0.18, 0.66, 0.16, 1.0 }
static const Color black = BLACK;
static const Color white = WHITE;

typedef enum { POLYGON, CAPSULE, RING } Kind;

typedef struct
{
  Kind kind;
  int count;            /* points of a polygon */
  const Point *points;
  Point a, b;           /* ends of a capsule, a: center of a ring */
  double radius;        /* of a capsule, or the ring's middle line */
  double width;         /* half the ring's line */
} Shape;

/* One layer: the union of its shapes, filled and outlined. */
typedef struct
{
  const Shape *shapes;
  int count;
  Color fill;
  Color border;
  double borderWidth;
  double angle;         /* the shapes turned around the center of the grid */
  int mirrored;
} Layer;

typedef struct
{
  double x, y, radius;  /* radius 0: no ball */
} Ball;

typedef struct
{
  const char *name;
  const char *aliases;  /* space separated */
  Point hot;
  const Layer *layers;
  int count;
  Ball ball;
} CursorDesign;

static double
segmentDistance(Point p, Point a, Point b)
{
  double dx = b.x - a.x, dy = b.y - a.y;
  double length = dx * dx + dy * dy;
  double t = length > 0 ? ((p.x - a.x) * dx + (p.y - a.y) * dy) / length : 0;

  t = fmin(1.0, fmax(0.0, t));
  return hypot(p.x - a.x - t * dx, p.y - a.y - t * dy);
}

static double
shapeDistance(const Shape *s, Point p)
{
  double d;
  int inside = 0, i, j;

  if (s->kind == CAPSULE)
    {
      return segmentDistance(p, s->a, s->b) - s->radius;
    }
  if (s->kind == RING)
    {
      return fabs(hypot(p.x - s->a.x, p.y - s->a.y) - s->radius) - s->width;
    }
  d = 1e9;
  for (i = 0, j = s->count - 1; i < s->count; j = i++)
    {
      Point a = s->points[i], b = s->points[j];

      d = fmin(d, segmentDistance(p, a, b));
      if ((a.y > p.y) != (b.y > p.y)
        && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x)
        {
          inside = !inside;
        }
    }
  return inside ? -d : d;
}

static double
layerDistance(const Layer *layer, Point p)
{
  double d = 1e9, x, y, c, s;
  int i;

  if (layer->mirrored)
    {
      p.x = GRID - p.x;
    }
  x = p.x - GRID / 2;
  y = p.y - GRID / 2;
  c = cos(-layer->angle);
  s = sin(-layer->angle);
  p.x = x * c - y * s + GRID / 2;
  p.y = x * s + y * c + GRID / 2;
  for (i = 0; i < layer->count; i++)
    {
      d = fmin(d, shapeDistance(&layer->shapes[i], p));
    }
  return d;
}

static double
coverage(double distance, double scale)
{
  return fmin(1.0, fmax(0.0, 0.5 - distance * scale));
}

static void
over(Color *dst, Color src, double amount)
{
  double keep = 1.0 - src.a * amount;

  dst->r = src.r * amount + dst->r * keep;
  dst->g = src.g * amount + dst->g * keep;
  dst->b = src.b * amount + dst->b * keep;
  dst->a = src.a * amount + dst->a * keep;
}

static double
smoothstep(double from, double to, double x)
{
  double t = fmin(1.0, fmax(0.0, (x - from) / (to - from)));

  return t * t * (3.0 - 2.0 * t);
}

/* The wait ball: six curved blades of color turning under a fixed gloss. */
static void
drawBall(Color *dst, const Ball *ball, Point p, double scale, double phase)
{
  static const Color blades[] = {
    { 0.05, 0.45, 0.95, 1 }, { 0.55, 0.20, 0.75, 1 },
    { 0.93, 0.16, 0.22, 1 }, { 1.00, 0.55, 0.05, 1 },
    { 0.99, 0.87, 0.10, 1 }, { 0.24, 0.74, 0.18, 1 }
  };
  double dx = (p.x - ball->x) / ball->radius;
  double dy = (p.y - ball->y) / ball->radius;
  double r = hypot(dx, dy);
  double inside = coverage((r - 1.0) * ball->radius, scale);
  double turn, position, blend, edge, shade, gloss, glow;
  Color color, rim = { 0.08, 0.08, 0.22, 1.0 };
  int first;

  if (inside <= 0)
    {
      return;
    }
  turn = (atan2(dy, dx) - phase + 1.9 * r) / (2 * PI);
  position = (turn - floor(turn)) * COUNT(blades);
  first = (int)position % COUNT(blades);
  /* Blades meet about one pixel wide, which keeps them sharp at all sizes. */
  edge = fmin(0.5, COUNT(blades)
    / (2 * PI * fmax(r, 0.05) * ball->radius * scale));
  blend = smoothstep(1.0 - edge, 1.0, position - floor(position));
  color = blades[first];
  color.r += (blades[(first + 1) % COUNT(blades)].r - color.r) * blend;
  color.g += (blades[(first + 1) % COUNT(blades)].g - color.g) * blend;
  color.b += (blades[(first + 1) % COUNT(blades)].b - color.b) * blend;

  shade = 1.0 - 0.45 * smoothstep(0.55, 1.0, r);
  color.r *= shade;
  color.g *= shade;
  color.b *= shade;

  /* Light gathering in the lower half, as in a glass sphere. */
  glow = 0.45 * (1.0 - smoothstep(0.0, 0.75, hypot(dx, dy - 0.75)));
  over(&color, white, glow);
  gloss = coverage((hypot(dx / 0.72, (dy + 0.50) / 0.43) - 1.0)
    * 0.43 * ball->radius, scale);
  over(&color, white, gloss * (0.85 - 0.75 * smoothstep(-0.9, -0.1, dy)));
  over(&color, rim, 0.55 * smoothstep(0.82, 1.0, r));

  over(dst, color, inside);
}

static XcursorPixel
pixel(Color c)
{
  return (XcursorPixel)lround(c.a * 255) << 24
    | (XcursorPixel)lround(c.r * 255) << 16
    | (XcursorPixel)lround(c.g * 255) << 8
    | (XcursorPixel)lround(c.b * 255);
}

static void
drawImage(XcursorImage *image, const CursorDesign *design, double phase)
{
  double scale = image->width / GRID;
  unsigned x, y;
  int i;

  for (y = 0; y < image->height; y++)
    {
      for (x = 0; x < image->width; x++)
        {
          Point p = { (x + 0.5) / scale, (y + 0.5) / scale };
          Point lit = { p.x - 0.3, p.y - 1.0 };
          Color color = { 0, 0, 0, 0 };
          double shadow = 0;

          for (i = 0; i < design->count; i++)
            {
              const Layer *layer = &design->layers[i];
              double d = layerDistance(layer, lit) - layer->borderWidth;

              shadow = fmax(shadow, 1.0 - smoothstep(-0.8, 1.1, d));
            }
          if (design->ball.radius > 0)
            {
              double d = hypot(lit.x - design->ball.x, lit.y - design->ball.y)
                - design->ball.radius;

              shadow = fmax(shadow, 1.0 - smoothstep(-0.8, 1.1, d));
            }
          over(&color, black, 0.35 * shadow);
          for (i = 0; i < design->count; i++)
            {
              const Layer *layer = &design->layers[i];
              double d = layerDistance(layer, p);

              over(&color, layer->border,
                coverage(d - layer->borderWidth, scale));
              over(&color, layer->fill, coverage(d, scale));
            }
          if (design->ball.radius > 0)
            {
              drawBall(&color, &design->ball, p, scale, phase);
            }
          image->pixels[y * image->width + x] = pixel(color);
        }
    }
}

#define POLY(p) { POLYGON, COUNT(p), p, { 0, 0 }, { 0, 0 }, 0, 0 }
#define LINE(ax, ay, bx, by, r) { CAPSULE, 0, NULL, { ax, ay }, { bx, by }, r, 0 }
#define CIRCLE(x, y, r, w) { RING, 0, NULL, { x, y }, { 0, 0 }, r, w }
/* Dark shapes are edged white, light ones black. */
#define DARK(s) { s, COUNT(s), BLACK, WHITE, 1.1, 0, 0 }
#define LIGHT(s) { s, COUNT(s), WHITE, BLACK, 0.8, 0, 0 }
#define TURNED(s, angle) { s, COUNT(s), BLACK, WHITE, 1.1, angle, 0 }

static const Point arrowPoints[] = {
  { 4, 2 }, { 4, 17.6 }, { 7.6, 14.2 }, { 10.2, 20.2 }, { 13.2, 18.9 },
  { 10.6, 13.1 }, { 15.6, 13.1 }
};
static const Shape arrow[] = { POLY(arrowPoints) };

static const Shape ibeam[] = {
  LINE(12, 5, 12, 19, 0.6), LINE(9.6, 4.2, 11.6, 5, 0.6),
  LINE(14.4, 4.2, 12.4, 5, 0.6), LINE(9.6, 19.8, 11.6, 19, 0.6),
  LINE(14.4, 19.8, 12.4, 19, 0.6), LINE(10.4, 14, 13.6, 14, 0.4)
};

static const Point palmPoints[] = {
  { 8.2, 11 }, { 17.6, 11 }, { 17.6, 15.5 }, { 15.8, 20.6 }, { 10.4, 20.6 },
  { 6.8, 15.6 }
};
static const Shape pointingHand[] = {
  POLY(palmPoints), LINE(9.6, 4, 9.6, 14, 1.4), LINE(12.4, 10, 12.4, 13, 1.35),
  LINE(14.9, 10.6, 14.9, 13, 1.3), LINE(17, 11.6, 17, 14, 1.15),
  LINE(5.9, 12.6, 9, 16, 1.35)
};
static const Shape openHand[] = {
  POLY(palmPoints), LINE(9.2, 6.4, 9.6, 13, 1.25), LINE(12.1, 5, 12.2, 13, 1.25),
  LINE(14.9, 5.8, 14.7, 13, 1.25), LINE(17.8, 8.2, 16.6, 14, 1.15),
  LINE(5.4, 10.8, 9, 15.5, 1.35)
};
static const Shape closedHand[] = {
  POLY(palmPoints), LINE(9.4, 10, 9.6, 13, 1.35), LINE(12.1, 9.4, 12.2, 13, 1.35),
  LINE(14.8, 9.7, 14.7, 13, 1.35), LINE(17, 10.8, 16.6, 14, 1.15),
  LINE(7, 12.2, 9, 15.5, 1.35)
};

static const Shape crosshair[] = {
  LINE(12, 3, 12, 21, 0.5), LINE(3, 12, 21, 12, 0.5)
};

static const Point doubleArrowPoints[] = {
  { 2, 12 }, { 7, 7 }, { 7, 10.7 }, { 17, 10.7 }, { 17, 7 }, { 22, 12 },
  { 17, 17 }, { 17, 13.3 }, { 7, 13.3 }, { 7, 17 }
};
static const Shape doubleArrow[] = { POLY(doubleArrowPoints) };

/* Pointing left, against the edge being moved. */
static const Point edgeArrowPoints[] = {
  { 5.5, 12 }, { 10.5, 7 }, { 10.5, 10.7 }, { 20, 10.7 }, { 20, 13.3 },
  { 10.5, 13.3 }, { 10.5, 17 }
};
static const Shape edgeArrow[] = {
  POLY(edgeArrowPoints), LINE(3.6, 5, 3.6, 19, 0.9)
};

/* Small heads: larger ones close off the corners between them with their
 * edges. */
static const Point northPoints[] = {
  { 12, 2 }, { 15.5, 6 }, { 13, 6 }, { 13, 11 }, { 18, 11 }, { 18, 8.5 },
  { 22, 12 }, { 18, 15.5 }, { 18, 13 }, { 13, 13 }, { 13, 18 }, { 15.5, 18 },
  { 12, 22 }, { 8.5, 18 }, { 11, 18 }, { 11, 13 }, { 6, 13 }, { 6, 15.5 },
  { 2, 12 }, { 6, 8.5 }, { 6, 11 }, { 11, 11 }, { 11, 6 }, { 8.5, 6 }
};
static const Shape fourArrows[] = { POLY(northPoints) };

static const Shape forbidden[] = {
  CIRCLE(12, 12, 7.5, 1.3), LINE(6.8, 6.8, 17.2, 17.2, 1.3)
};

/* Badges beside the arrow. */
static const Shape plusDisc[] = { LINE(18, 18, 18, 18, 4.4) };
static const Shape plusSign[] = {
  LINE(15.6, 18, 20.4, 18, 0.65), LINE(18, 15.6, 18, 20.4, 0.65)
};
static const Point linkHead[] = { { 17, 13.5 }, { 22, 16 }, { 17, 19.5 } };
static const Shape linkArrow[] = {
  POLY(linkHead), LINE(14.6, 21.4, 15.4, 18.2, 1), LINE(15.4, 18.2, 18, 16.5, 1)
};
static const Shape question[] = {
  LINE(15.7, 13.6, 17, 12.4, 0.8), LINE(17, 12.4, 19.2, 12.4, 0.8),
  LINE(19.2, 12.4, 20.5, 13.9, 0.8), LINE(20.5, 13.9, 20, 15.5, 0.8),
  LINE(20, 15.5, 18.1, 17, 0.8), LINE(18.1, 17, 18.1, 18.4, 0.8),
  LINE(18.1, 21.2, 18.1, 21.2, 1.05)
};

#define BADGE_PLUS { plusDisc, COUNT(plusDisc), GREEN, WHITE, 0.8, 0, 0 }, \
  { plusSign, COUNT(plusSign), WHITE, WHITE, 0, 0, 0 }

static const Layer arrowLayers[] = { DARK(arrow) };
static const Layer mirroredArrowLayers[] = {
  { arrow, COUNT(arrow), BLACK, WHITE, 1.1, 0, 1 }
};
static const Layer ibeamLayers[] = { { ibeam, COUNT(ibeam), BLACK, WHITE, 0.7, 0, 0 } };
static const Layer pointingLayers[] = { LIGHT(pointingHand) };
static const Layer openLayers[] = { LIGHT(openHand) };
static const Layer closedLayers[] = { LIGHT(closedHand) };
static const Layer crosshairLayers[] = { { crosshair, COUNT(crosshair), BLACK, WHITE, 0.7, 0, 0 } };
static const Layer forbiddenLayers[] = { DARK(forbidden) };
static const Layer fourLayers[] = { DARK(fourArrows) };
static const Layer copyLayers[] = { DARK(arrow), BADGE_PLUS };
static const Layer linkLayers[] = { DARK(arrow), DARK(linkArrow) };
static const Layer helpLayers[] = { DARK(arrow), DARK(question) };

#define HALF_TURN 3.14159265358979323846
static const Layer horizontalLayers[] = { DARK(doubleArrow) };
static const Layer verticalLayers[] = { TURNED(doubleArrow, HALF_TURN / 2) };
static const Layer fallingLayers[] = { TURNED(doubleArrow, HALF_TURN / 4) };
static const Layer risingLayers[] = { TURNED(doubleArrow, -HALF_TURN / 4) };
static const Layer westLayers[] = { DARK(edgeArrow) };
static const Layer northLayers[] = { TURNED(edgeArrow, HALF_TURN / 2) };
static const Layer eastLayers[] = { TURNED(edgeArrow, HALF_TURN) };
static const Layer southLayers[] = { TURNED(edgeArrow, -HALF_TURN / 2) };

#define NO_BALL { 0, 0, 0 }
#define PLAIN(name, aliases, x, y, layers) \
  { name, aliases, { x, y }, layers, COUNT(layers), NO_BALL }

static const CursorDesign designs[] = {
  PLAIN("left_ptr", "default arrow top_left_arrow X_cursor context-menu",
    4, 2, arrowLayers),
  PLAIN("right_ptr", "draft_large draft_small", 20, 2, mirroredArrowLayers),
  PLAIN("xterm", "text ibeam", 12, 12, ibeamLayers),
  PLAIN("hand2", "hand pointer pointing_hand", 9.6, 3, pointingLayers),
  PLAIN("hand1", "grab openhand", 12, 12, openLayers),
  PLAIN("closedhand", "grabbing dnd-none", 12, 12, closedLayers),
  PLAIN("crosshair", "cross tcross cell plus", 12, 12, crosshairLayers),
  PLAIN("sb_h_double_arrow", "h_double_arrow ew-resize col-resize size_hor "
    "split_h", 12, 12, horizontalLayers),
  PLAIN("sb_v_double_arrow", "v_double_arrow double_arrow ns-resize row-resize "
    "size_ver split_v", 12, 12, verticalLayers),
  PLAIN("bd_double_arrow", "nwse-resize size_fdiag top_left_corner nw-resize "
    "bottom_right_corner se-resize ul_angle lr_angle", 12, 12, fallingLayers),
  PLAIN("fd_double_arrow", "nesw-resize size_bdiag top_right_corner ne-resize "
    "bottom_left_corner sw-resize ur_angle ll_angle", 12, 12, risingLayers),
  PLAIN("left_side", "w-resize left_tee", 4, 12, westLayers),
  PLAIN("top_side", "n-resize top_tee", 12, 4, northLayers),
  PLAIN("right_side", "e-resize right_tee", 20, 12, eastLayers),
  PLAIN("bottom_side", "s-resize bottom_tee", 12, 20, southLayers),
  PLAIN("fleur", "move all-scroll size_all dnd-move", 12, 12, fourLayers),
  PLAIN("crossed_circle", "not-allowed no-drop forbidden circle", 12, 12,
    forbiddenLayers),
  PLAIN("copy", "dnd-copy", 4, 2, copyLayers),
  PLAIN("link", "alias dnd-link", 4, 2, linkLayers),
  PLAIN("question_arrow", "help whats_this left_ptr_help", 4, 2, helpLayers),
  { "watch", "wait", { 12, 12 }, NULL, 0, { 12, 12, 9.5 } },
  /* The two hashes are names some toolkits still ask for. */
  { "left_ptr_watch", "progress half-busy 3ecb610c1bf2410f44200f48c40d3599 "
    "08e8e1c95fe2fc01f976f1e063a24ccd", { 4, 2 }, arrowLayers,
    COUNT(arrowLayers), { 17.4, 17, 5.6 } }
};

static void
fail(const char *what, const char *path)
{
  fprintf(stderr, "makecursors: %s %s: %s\n", what, path, strerror(errno));
  exit(EXIT_FAILURE);
}

static void
writeCursor(const char *directory, const CursorDesign *design)
{
  int frames = design->ball.radius > 0 ? BALL_FRAMES : 1;
  XcursorImages *images = XcursorImagesCreate(COUNT(sizes) * frames);
  char path[1024], aliases[256];
  char *alias;
  int s, f;

  if (images == NULL)
    {
      fail("no memory for", design->name);
    }
  for (s = 0; s < COUNT(sizes); s++)
    {
      for (f = 0; f < frames; f++)
        {
          XcursorImage *image = XcursorImageCreate(sizes[s], sizes[s]);

          if (image == NULL)
            {
              fail("no memory for", design->name);
            }
          image->size = sizes[s];
          image->xhot = lround(design->hot.x * sizes[s] / GRID);
          image->yhot = lround(design->hot.y * sizes[s] / GRID);
          image->delay = frames > 1 ? BALL_DELAY_MS : 0;
          drawImage(image, design, 2 * PI * f / frames);
          images->images[images->nimage++] = image;
        }
    }
  snprintf(path, sizeof(path), "%s/%s", directory, design->name);
  if (!XcursorFilenameSaveImages(path, images))
    {
      fail("cannot write", path);
    }
  XcursorImagesDestroy(images);

  snprintf(aliases, sizeof(aliases), "%s", design->aliases);
  for (alias = strtok(aliases, " "); alias; alias = strtok(NULL, " "))
    {
      snprintf(path, sizeof(path), "%s/%s", directory, alias);
      if (unlink(path) != 0 && errno != ENOENT)
        {
          fail("cannot replace", path);
        }
      if (symlink(design->name, path) != 0)
        {
          fail("cannot link", path);
        }
    }
}

int
main(int argc, char **argv)
{
  int i;

  if (argc != 2)
    {
      fprintf(stderr, "usage: makecursors <cursor directory>\n");
      return EXIT_FAILURE;
    }
  if (mkdir(argv[1], 0755) != 0 && errno != EEXIST)
    {
      fail("cannot create", argv[1]);
    }
  for (i = 0; i < COUNT(designs); i++)
    {
      writeCursor(argv[1], &designs[i]);
    }
  return EXIT_SUCCESS;
}
