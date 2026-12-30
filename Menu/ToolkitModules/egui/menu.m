/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the control server says about the menus, without any connection to it.
 *
 * ui.menu.list returns a flat list in menu order, each row with the titles of
 * the menus above it ("path").  Two shapes are in use:
 *   photocraft   id, label, path, shortcut, enabled, checked, mixed;
 *                separators have the label "---" and no id
 *   vectorcraft  command, params, label, path, shortcut, enabled
 *   soundcraft   command, path ("File > Open > Session..."); the rest is told
 *                by engine.commands, and several items share a command
 *
 * A program with a ribbon has no menus.  engine.commands lists what its ribbon
 * can do, so the tabs become menus and their groups are set apart by lines:
 *   wordcraft    id, label, location ("Home \u203a Font"), shortcut, enabled,
 *                params (a description for people: {"value"?: bool})
 *   gridcraft    the same with menu (["Home", "Cells", "Format"]) for location
 *   deckcraft    like gridcraft; what belongs to the window has no menu
 *   solvecraft   the same with tab and panel ("SOLID", "CREATE") for location
 *
 * Only PhotoCraft says in its rows what is checked.  The others tell the state
 * behind some of their items elsewhere, and the tables of marks say where.  An item that is
 * not in there gets no mark: its state is not told, and guessing it is worse. */

#import "menu.h"
#include <string.h>

/* An item is checked when the value at path in the answer to the request number
   request is true or, with expected, is that text. */
typedef struct
{
  const char *command;
  int request;
  const char *path;
  const char *expected;
} Mark;

struct GadEguiProgram
{
  const char *name;
  int ribbon; /* has no menus, the ribbon's commands stand in for them */
  const char *const *tabs;
  const char *const *states; /* what to ask for the marks: a method, or a command to execute */
  const Mark *marks;
  int redundantTop; /* points, see GadEguiRedundantTop */
  int tokenless;
  int pathRows;    /* the rows are soundcraft's */
  int invokesByName; /* ui.menu.invoke takes commands, which act on the selection when given nothing */
  const struct Place *places;
  const char *start; /* the method that opens the start screen its server suppresses */
};

/* Where a command belongs that the program lists without a place. */
struct Place
{
  const char *command, *menu, *group;
};

static const char *const kWordTabs[] = { "File", "Edit", "Home", "Insert", "Draw", "Design",
  "Layout", "References", "Mailings", "Review", "View", "Developer", NULL };
static const char *const kGridTabs[] = { "File", "Edit", "Home", "Insert", "Draw", "Page Layout",
  "Formulas", "Data", "Review", "View", "Automate", NULL };

static const char *const kDeckTabs[] = { "File", "Edit", "Home", "Insert", "Arrange", "Design",
  "Transitions", "Animations", "Slide Show", "Review", "View", "Help", NULL };
static const char *const kSolveTabs[] = { "File", "Edit", "Sketch", "Solid", "Surface", "Sheet Metal",
  "Plastic", NULL };

/* The dialogs for opening and saving are left out: Open and Save As have a
   shortcut and ask by themselves. */
static const struct Place kDeckPlaces[] = {
  { "app.exportDialog", "File", "" },
  { "app.preferences", "Edit", "Preferences" },
  { "app.insertPictureDialog", "Insert", "Images" },
  { "app.insertAudioDialog", "Insert", "Media" },
  { "app.insertVideoDialog", "Insert", "Media" },
  { "show.presenter", "Slide Show", "Set Up" },
  { "show.end", "Slide Show", "Start Slide Show" },
  { "view.normal", "View", "Views" },
  { "view.outline", "View", "Views" },
  { "view.sorter", "View", "Views" },
  { "view.notesPage", "View", "Views" },
  { "view.reading", "View", "Views" },
  { "view.notes", "View", "Show" },
  { "view.ruler", "View", "Show" },
  { "view.gridlines", "View", "Show" },
  { "view.guides", "View", "Show" },
  { "view.zoomIn", "View", "Zoom" },
  { "view.zoomOut", "View", "Zoom" },
  { "view.fit", "View", "Zoom" },
  { "view.collapseRibbon", "View", "Window" },
  { "view.dark", "View", "Window" },
  { "view.grayscale", "View", "Window" },
  { "app.palette", "Help", "" },
  { "app.links", "Help", "" },
  { "app.about", "Help", "" },
  { NULL, NULL, NULL }
};
static const struct Place kSolvePlaces[] = {
  { "file.new", "File", "" },
  { "doc.open", "File", "" },
  { "file.save", "File", "" },
  { "edit.undo", "Edit", "Undo" },
  { "edit.redo", "Edit", "Undo" },
  { "select.clear", "Edit", "Select" },
  { NULL, NULL, NULL }
};

static const char *const kSoundStates[] = { "engine.commands", "ui.inspect", NULL };
#define SOUND_COMMANDS 0
static const Mark kSoundMarks[] = {
  { "window.mix", 1, "ui.window", "Mix" },
  { "window.edit", 1, "ui.window", "Edit" },
  { "window.narrow_mix", 1, "ui.narrow_mix", NULL },
  { "window.universe", 1, "ui.show_universe", NULL },
  { "window.track_list", 1, "ui.show_tracks_list", NULL },
  { "window.clip_list_view", 1, "ui.show_clip_list", NULL },
  { "window.clip_list", 1, "ui.show_clip_list", NULL },
  { "window.midi_editor", 1, "ui.show_midi_editor", NULL },
  { "window.score", 1, "ui.show_score", NULL },
  { "window.event_list", 1, "ui.show_event_list", NULL },
  { "window.midi_keyboard", 1, "ui.show_midi_keyboard", NULL },
  { "window.clip_effects", 1, "ui.show_clip_effects", NULL },
  { "window.task_manager", 1, "ui.show_task_manager", NULL },
  { "window.transport", 1, "ui.show_transport", NULL },
  { "window.big_counter", 1, "ui.show_big_counter", NULL },
  { "window.automation", 1, "ui.show_automation", NULL },
  { "window.memory_locations", 1, "ui.show_memory_locations", NULL },
  { "window.video_universe", 1, "ui.show_video_universe", NULL },
  { "window.video", 1, "ui.show_video", NULL },
  { "window.color_palette", 1, "ui.show_color_palette", NULL },
  { "window.metadata", 1, "ui.show_metadata", NULL },
  { "window.undo_history", 1, "ui.show_undo_history", NULL },
  { "window.search", 1, "ui.show_search", NULL },
  { "window.disk_usage", 1, "ui.show_disk_usage", NULL },
  { "window.system_usage", 1, "ui.show_system_usage", NULL },
  { NULL, 0, NULL, NULL }
};

static const char *const kDeckStates[] = { "ui.inspect", NULL };
static const Mark kDeckMarks[] = {
  { "view.normal", 0, "ui.view", "normal" },
  { "view.outline", 0, "ui.view", "outline" },
  { "view.sorter", 0, "ui.view", "sorter" },
  { "view.notesPage", 0, "ui.view", "notesPage" },
  { "view.notes", 0, "ui.notes", NULL },
  { "view.ruler", 0, "ui.ruler", NULL },
  { "view.gridlines", 0, "ui.gridlines", NULL },
  { "view.guides", 0, "ui.guides", NULL },
  { "view.collapseRibbon", 0, "ui.ribbonCollapsed", NULL },
  { "view.dark", 0, "ui.brightness", "dark" },
  { "view.grayscale", 0, "ui.grayscale", NULL },
  { "show.presenter", 0, "ui.presenterView", NULL },
  { NULL, 0, NULL, NULL }
};

static const char *const kVectorStates[] = { "ui.inspect", "ui.docking", NULL };
static const Mark kVectorMarks[] = {
  { "view.pixelPreview", 0, "ui.view.pixel_preview", NULL },
  { "view.trimView", 0, "ui.view.trim_view", NULL },
  { "view.snapToPixel", 0, "ui.view.snap_to_pixel", NULL },
  { "view.snapToGlyph", 0, "ui.view.snap_to_glyph", NULL },
  { "view.snapToGrid", 0, "ui.view.snap_to_grid", NULL },
  { "view.snapToPoint", 0, "ui.view.snap_to_point", NULL },
  { "view.smartGuides", 0, "ui.view.smart_guides", NULL },
  { "edit.autoSpellCheck", 0, "ui.view.auto_spell_check", NULL },
  { "window.control", 0, "ui.control_bar", NULL },
  { "window.helpBar", 0, "ui.help_bar", NULL },
  { "window.toolbarAdvanced", 0, "ui.toolbar_advanced", NULL },
  { "window.toolbarCompact", 0, "ui.toolbar_compact", NULL },
  { "window.taskBar", 0, "ui.task_bar", NULL },
  { NULL, 0, NULL, NULL }
};
#define VECTOR_DOCKING 1

static const char *const kWordStates[] = { "format.state", "view.state", NULL };
static const Mark kWordMarks[] = {
  { "format.bold", 0, "bold", NULL },
  { "format.italic", 0, "italic", NULL },
  { "format.underline", 0, "underline", NULL },
  { "format.strikethrough", 0, "strike", NULL },
  { "format.border", 0, "border", NULL },
  { "format.subscript", 0, "subscript", NULL },
  { "format.superscript", 0, "superscript", NULL },
  { "format.allCaps", 0, "caps", NULL },
  { "format.smallCaps", 0, "smallCaps", NULL },
  { "format.hidden", 0, "hidden", NULL },
  { "edit.clipboardPane", 1, "clipboardPane", NULL },
  { "view.printLayout", 1, "mode", "print" },
  { "view.webLayout", 1, "mode", "web" },
  { "view.draft", 1, "mode", "draft" },
  { "view.outline", 1, "mode", "outline" },
  { "view.hideWhiteSpace", 1, "hideWhiteSpace", NULL },
  { "view.focus", 1, "focusMode", NULL },
  { "view.fullScreenView", 1, "fullScreenView", NULL },
  { "view.fullScreen", 1, "fullScreen", NULL },
  { "view.gridlines", 1, "gridlines", NULL },
  { "view.ruler", 1, "ruler", NULL },
  { "view.marks", 1, "marks", NULL },
  { "view.fieldCodes", 1, "fieldCodes", NULL },
  { "view.darkMode", 1, "darkMode", NULL },
  { "view.navigationPane", 1, "navPane", NULL },
  { "view.stylesPane", 1, "stylesPane", NULL },
  { "styles.pane", 1, "stylesPane", NULL },
  { "styles.inspector", 1, "styleInspector", NULL },
  { "view.commentsPane", 1, "commentsPane", NULL },
  { "view.accessibilityPane", 1, "accessibilityPane", NULL },
  { "view.altTextPane", 1, "altTextPane", NULL },
  { "view.formatShapePane", 1, "formatShapePane", NULL },
  { "table.viewGridlines", 1, "tableGridlines", NULL },
  { "review.hideInk", 1, "hideInk", NULL },
  { "review.proofing", 1, "proofing", NULL },
  { "review.showMarkup", 1, "showMarkup", NULL },
  { "developer.designMode", 1, "designMode", NULL },
  { NULL, 0, NULL, NULL }
};

static const char *const kGridStates[] = { "cell.get", NULL };
static const Mark kGridMarks[] = {
  { "home.bold", 0, "style.font.bold", NULL },
  { "home.italic", 0, "style.font.italic", NULL },
  { "home.underline", 0, "style.font.underline", "Single" },
  { "home.doubleUnderline", 0, "style.font.underline", "Double" },
  { "home.strikethrough", 0, "style.font.strike", NULL },
  { "home.superscript", 0, "style.font.vert", "Superscript" },
  { "home.subscript", 0, "style.font.vert", "Subscript" },
  { "home.alignLeft", 0, "style.align.h", "Left" },
  { "home.alignCenter", 0, "style.align.h", "Center" },
  { "home.alignRight", 0, "style.align.h", "Right" },
  { "home.justify", 0, "style.align.h", "Justify" },
  { "home.alignTop", 0, "style.align.v", "Top" },
  { "home.alignMiddle", 0, "style.align.v", "Center" },
  { "home.alignBottom", 0, "style.align.v", "Bottom" },
  { "home.wrapText", 0, "style.align.wrap", NULL },
  { "home.lockCell", 0, "style.protection.locked", NULL },
  { NULL, 0, NULL, NULL }
};

static const GadEguiProgram kPrograms[] = {
  { .name = "photocraft", .redundantTop = 32 },
  { .name = "vectorcraft", .states = kVectorStates, .marks = kVectorMarks },
  { .name = "wordcraft", .ribbon = 1, .tabs = kWordTabs, .states = kWordStates, .marks = kWordMarks },
  { .name = "gridcraft", .ribbon = 1, .tabs = kGridTabs, .states = kGridStates, .marks = kGridMarks },
  { .name = "soundcraft", .states = kSoundStates, .marks = kSoundMarks, .tokenless = 1, .pathRows = 1 },
  { .name = "deckcraft", .ribbon = 1, .tabs = kDeckTabs, .states = kDeckStates, .marks = kDeckMarks,
    .tokenless = 1, .invokesByName = 1, .places = kDeckPlaces },
  { .name = "solvecraft", .ribbon = 1, .tabs = kSolveTabs, .tokenless = 1, .places = kSolvePlaces,
    .start = "ui.home" },
};

/* GridCraft commands that act at once or refuse when run without values, while
   the ribbon opens a dialog for them.  ui.dialog opens the same one. */
static const struct { const char *command, *dialog; } kDialogs[] = {
  { "edit.fillSeries", "series" },
  { "edit.goToSpecial", "goToSpecial" },
  { "home.rowHeight", "rowHeight" },
  { "home.columnWidth", "columnWidth" },
  { "home.defaultWidth", "defaultWidth" },
  { "home.insertCells", "insertCells" },
  { "home.deleteCells", "deleteCells" },
  { "home.manageRules", "manageRules" },
  { "sheet.rename", "renameSheet" },
  { "sheet.move", "moveSheet" },
  { "sheet.unhide", "unhideSheet" },
  { "insert.picture", "insertPicture" },
  { "insert.recommendedCharts", "recommendedCharts" },
  { "insert.sparkline", "sparkline" },
  { "insert.equation", "equation" },
  { "pageLayout.headerFooter", "headerFooter" },
  { "pageLayout.pageSetup", "pageSetup" },
  { "formulas.defineName", "defineName" },
  { "formulas.errorChecking", "errorChecking" },
  { "formulas.evaluateFormula", "evaluateFormula" },
  { "data.sort", "sort" },
  { "data.advancedFilter", "advancedFilter" },
  { "data.validation", "dataValidation" },
  { "data.textToColumns", "textToColumns" },
  { "data.removeDuplicates", "removeDuplicates" },
  { "data.outlineSettings", "outlineSettings" },
  { "data.subtotal", "subtotal" },
  { "data.goalSeek", "goalSeek" },
  { "data.forecastSheet", "forecastSheet" },
  { "data.solver", "solver" },
  { "data.analysisToolPak", "analysisToolPak" },
  { "review.workbookStatistics", "statistics" },
  { "review.checkAccessibility", "accessibility" },
  { "review.protectSheet", "protectSheet" },
  { "review.unprotectSheet", "unprotectSheet" },
  { "review.protectWorkbook", "protectWorkbook" },
  { "review.allowEditRanges", "allowEditRanges" },
  { "view.zoom", "zoom" },
  { "view.arrangeAll", "arrangeAll" },
  { "view.macros", "macros" },
  { "macro.record", "recordMacro" },
};

/* Commands that only return an answer: chosen in a menu they would show
   nothing. */
static const char *const kAnswers[] = {
  "edit.undoHistory", "format.state", "view.state", "readAloud.status", "styles.inspect", "layout.section",
  "arrange.selectionPane", "automate.allScripts", "data.queriesConnections", "data.scenarioManager",
  "formulas.dateTime", "formulas.financial", "formulas.logical", "formulas.lookupReference",
  "formulas.mathTrig", "formulas.recentlyUsed", "formulas.removeArrows", "formulas.text",
  "formulas.traceDependents", "formulas.traceError", "formulas.tracePrecedents", "home.addIns",
  "pageLayout.printTitles", "review.accessibility", "view.switchWindows",
};

const GadEguiProgram *GadEguiProgramNamed(const char *name)
{
  for (size_t i = 0; i < sizeof kPrograms / sizeof kPrograms[0]; i++)
    {
      if (strcmp(kPrograms[i].name, name) == 0)
        {
          return &kPrograms[i];
        }
    }
  return NULL;
}

BOOL GadEguiNeedsToken(const GadEguiProgram *program)
{
  return !program->tokenless;
}

NSDictionary *GadEguiStartRequest(const GadEguiProgram *program)
{
  return program->start ? @{ @"method" : [NSString stringWithUTF8String:program->start],
                             @"params" : @{ @"open" : @YES } } : nil;
}

NSDictionary *GadEguiListRequest(const GadEguiProgram *program)
{
  return @{ @"method" : program->ribbon ? @"engine.commands" : @"ui.menu.list", @"params" : @{} };
}

NSArray *GadEguiStateRequests(const GadEguiProgram *program)
{
  NSMutableArray *requests = [NSMutableArray array];
  for (const char *const *name = program->states; name != NULL && *name != NULL; name++)
    {
      NSString *what = [NSString stringWithUTF8String:*name];
      [requests addObject:program->ribbon && ![what hasPrefix:@"ui."]
          ? @{ @"method" : @"engine.execute", @"params" : @{ @"command" : what, @"params" : @{} } }
          : @{ @"method" : what, @"params" : @{} }];
    }
  return requests;
}

NSDictionary *GadEguiScaleRequest(const GadEguiProgram *program)
{
  return program->redundantTop > 0 ? @{ @"method" : @"ui.inspect", @"params" : @{} } : nil;
}

uint32_t GadEguiRedundantTop(const GadEguiProgram *program, id result)
{
  id window = [result isKindOfClass:[NSDictionary class]] ? [result objectForKey:@"window"] : nil;
  id scale = [window isKindOfClass:[NSDictionary class]] ? [window objectForKey:@"pixelsPerPoint"] : nil;
  double pixels = [scale isKindOfClass:[NSNumber class]] ? [scale doubleValue] : 0;
  /* Rounded down: a line of the row is a flaw, a missing line of the content
     below it a loss. */
  return pixels > 0 && pixels <= 16 ? (uint32_t)(program->redundantTop * pixels) : 0;
}

static id Value(NSDictionary *row, NSString *key, Class kind)
{
  id value = [row objectForKey:key];
  return [value isKindOfClass:kind] ? value : nil;
}

static BOOL Flag(NSDictionary *row, NSString *key)
{
  return [Value(row, key, [NSNumber class]) boolValue];
}

static void ReleaseRow(void *widget)
{
  (void)(__bridge_transfer NSDictionary *)widget;
}

NSDictionary *GadEguiRowForWidget(void *widget)
{
  return (__bridge NSDictionary *)widget;
}

int GadEguiShortcut(NSDictionary *row, unsigned *keyval, unsigned *mods)
{
  /* Several shortcuts for one command are separated by " / ". */
  NSString *shortcut = [[Value(row, @"shortcut", [NSString class])
      componentsSeparatedByString:@" / "] firstObject];
  /* SoundCraft has Cmd+Ctrl+X beside Cmd+X.  There is only one such key here. */
  if ([shortcut rangeOfString:@"Cmd+"].location != NSNotFound
      && [shortcut rangeOfString:@"Ctrl+"].location != NSNotFound)
    {
      return 0;
    }
  /* The programs write Cmd or Mod for the primary modifier. */
  for (NSString *primary in @[ @"Cmd+", @"Mod+" ])
    {
      shortcut = [shortcut stringByReplacingOccurrencesOfString:primary withString:@"Ctrl+"];
    }
  return gad_parse_accel_label([shortcut UTF8String], NULL, keyval, mods);
}

static GadNode *Submenu(GadNode *parent, NSString *title)
{
  const char *name = [title UTF8String];
  GadNode *node;
  for (int i = 0; i < parent->nchildren; i++)
    {
      if (parent->children[i]->has_submenu && strcmp(parent->children[i]->title, name) == 0)
        {
          return parent->children[i];
        }
    }
  node = gad_node_new();
  if (node == NULL)
    {
      return NULL;
    }
  node->title = strdup(name);
  node->enabled = 1;
  node->has_submenu = 1;
  gad_node_add_child(parent, node);
  return node;
}

/* The value at a path of keys with dots, nil when the answer has none. */
static id ValueAtPath(id value, const char *path)
{
  for (NSString *key in [[NSString stringWithUTF8String:path] componentsSeparatedByString:@"."])
    {
      value = [value isKindOfClass:[NSDictionary class]] ? [value objectForKey:key] : nil;
    }
  return value;
}

/* VectorCraft draws the panel in front of a group and, in a column of icons,
   the one that is open beside it.  A minimized group shows only its titles. */
static void AddPanelsInFront(id node, NSMutableSet *shown)
{
  if ([node isKindOfClass:[NSArray class]])
    {
      for (id child in node)
        {
          AddPanelsInFront(child, shown);
        }
    }
  else if ([node isKindOfClass:[NSDictionary class]] && !Flag(node, @"iconic"))
    {
      NSArray *panels = Value(node, @"panels", [NSArray class]);
      NSNumber *active = Value(node, @"active", [NSNumber class]);
      if (active != nil && [active unsignedIntegerValue] < [panels count] && !Flag(node, @"minimized"))
        {
          [shown addObject:[panels objectAtIndex:[active unsignedIntegerValue]]];
        }
      for (id child in [node allValues])
        {
          AddPanelsInFront(child, shown);
        }
    }
}

static NSSet *ShownPanels(NSDictionary *docking)
{
  NSMutableSet *shown = [NSMutableSet set];
  if ([docking isKindOfClass:[NSDictionary class]] && Flag(docking, @"panelsShown"))
    {
      NSString *flyout = Value(docking, @"flyout", [NSString class]);
      NSDictionary *layout = Value(docking, @"layout", [NSDictionary class]);
      /* The home screen hides floating tools and does not say so: only docked
         tools count. */
      AddPanelsInFront([layout objectForKey:@"floating"], shown);
      [shown removeObject:@"tools"];
      AddPanelsInFront([layout objectForKey:@"root"], shown);
      if (flyout != nil)
        {
          [shown addObject:flyout];
        }
    }
  return shown;
}

/* The commands of the program that are switched on. */
static NSSet *CheckedCommands(const GadEguiProgram *program, NSArray *states)
{
  NSMutableSet *checked = [NSMutableSet set];
  for (const Mark *mark = program->marks; mark != NULL && mark->command != NULL; mark++)
    {
      id value = (NSUInteger)mark->request < [states count]
          ? ValueAtPath([states objectAtIndex:(NSUInteger)mark->request], mark->path) : nil;
      if (mark->expected != NULL
              ? [value isEqual:[NSString stringWithUTF8String:mark->expected]]
              : [value isKindOfClass:[NSNumber class]] && [value boolValue])
        {
          [checked addObject:[NSString stringWithUTF8String:mark->command]];
        }
    }
  return checked;
}

static NSArray *RowsWithMarks(const GadEguiProgram *program, NSArray *rows, NSArray *states)
{
  NSSet *checked = CheckedCommands(program, states);
  NSSet *panels = program->marks == kVectorMarks && [states count] > VECTOR_DOCKING
      ? ShownPanels([states objectAtIndex:VECTOR_DOCKING]) : nil;
  NSMutableArray *marked;
  if ([checked count] == 0 && [panels count] == 0)
    {
      return rows;
    }
  marked = [NSMutableArray arrayWithCapacity:[rows count]];
  for (NSDictionary *row in rows)
    {
      BOOL valid = [row isKindOfClass:[NSDictionary class]];
      NSString *command = valid ? Value(row, @"id", [NSString class]) ?: Value(row, @"command", [NSString class]) : nil;
      BOOL on = command != nil && [checked containsObject:command];
      if ([command isEqualToString:@"window.panel"])
        {
          NSString *panel = Value(Value(row, @"params", [NSDictionary class]), @"panel", [NSString class]);
          on = panel != nil && [panels containsObject:panel];
        }
      else if ([command isEqualToString:@"window.toolbar"])
        {
          on = [panels containsObject:@"tools"];
        }
      if (on)
        {
          NSMutableDictionary *item = [row mutableCopy];
          [item setObject:@YES forKey:@"checked"];
          [marked addObject:item];
        }
      else
        {
          [marked addObject:row];
        }
    }
  return marked;
}

static NSString *CommandOfRow(NSDictionary *row)
{
  return Value(row, @"id", [NSString class]) ?: Value(row, @"command", [NSString class]);
}

/* The rows of SoundCraft with what its commands tell about them. */
static NSArray *RowsForPaths(NSArray *rows, NSArray *commands)
{
  NSMutableDictionary *told = [NSMutableDictionary dictionary];
  NSCountedSet *uses = [NSCountedSet set];
  NSMutableArray *items = [NSMutableArray array];

  if ([commands isKindOfClass:[NSArray class]])
    {
      for (NSDictionary *command in commands)
        {
          NSString *name = [command isKindOfClass:[NSDictionary class]] ? CommandOfRow(command) : nil;
          if (name != nil)
            {
              [told setObject:command forKey:name];
            }
        }
    }
  for (NSDictionary *row in rows)
    {
      NSString *name = [row isKindOfClass:[NSDictionary class]] ? CommandOfRow(row) : nil;
      if (name != nil)
        {
          [uses addObject:name];
        }
    }
  for (NSDictionary *row in rows)
    {
      NSString *place = [row isKindOfClass:[NSDictionary class]] ? Value(row, @"path", [NSString class]) : nil;
      NSArray *titles = [place componentsSeparatedByString:@" > "];
      NSString *name = place ? CommandOfRow(row) : nil;
      NSDictionary *command = name ? [told objectForKey:name] : nil;
      NSMutableDictionary *item;
      if ([titles count] < 2)
        {
          continue;
        }
      item = [@{ @"label" : [titles lastObject], @"invoke" : place,
                 @"path" : [titles subarrayWithRange:NSMakeRange(0, [titles count] - 1)],
                 @"enabled" : @(command != nil && Flag(command, @"enabled")) } mutableCopy];
      if (name != nil)
        {
          [item setObject:name forKey:@"command"];
        }
      /* The shortcut of a command belongs to none of the items that share it. */
      if ([command objectForKey:@"shortcut"] != nil && [uses countForObject:name] == 1)
        {
          [item setObject:[command objectForKey:@"shortcut"] forKey:@"shortcut"];
        }
      [items addObject:item];
    }
  return items;
}

/* Where the row belongs as titles from the menu bar down, nil when nowhere.
   *group is the part of the menu that lines set apart. */
static NSArray *PathForRow(NSDictionary *row, NSString **group)
{
  NSString *location = Value(row, @"location", [NSString class]);
  NSArray *parts = Value(row, @"menu", [NSArray class]);
  NSString *menu;

  *group = nil;
  if ([parts count] > 0)
    {
      *group = [parts count] > 1 ? [parts objectAtIndex:1] : @"";
      return [parts count] > 2
          ? [@[ [parts objectAtIndex:0] ] arrayByAddingObjectsFromArray:
                 [parts subarrayWithRange:NSMakeRange(2, [parts count] - 2)]]
          : @[ [parts objectAtIndex:0] ];
    }
  if (location == nil)
    {
      /* Commands outside the menus are listed with an empty path. */
      NSArray *path = Value(row, @"path", [NSArray class]);
      return [path count] > 0 ? path : nil;
    }
  parts = [location componentsSeparatedByString:@" \u203a "];
  menu = [parts objectAtIndex:0];
  /* Undo, Redo and Repeat. */
  if ([menu isEqualToString:@"Quick Access Toolbar"])
    {
      menu = @"Edit";
    }
  *group = [parts count] > 1 ? [parts objectAtIndex:1] : @"";
  return [parts count] > 2 ? @[ menu, [parts objectAtIndex:2] ] : @[ menu ];
}

/* The same for a command of a ribbon. */
static NSArray *PlaceForCommand(const GadEguiProgram *program, NSDictionary *row, NSString **group)
{
  NSString *command = Value(row, @"id", [NSString class]);
  NSString *tab = Value(row, @"tab", [NSString class]);
  for (const struct Place *place = program->places; place != NULL && place->command != NULL; place++)
    {
      if ([command isEqualToString:[NSString stringWithUTF8String:place->command]])
        {
          *group = [NSString stringWithUTF8String:place->group];
          return @[ [NSString stringWithUTF8String:place->menu] ];
        }
    }
  if ([tab length] > 0)
    {
      *group = Value(row, @"panel", [NSString class]) ?: @"";
      return @[ [tab capitalizedString] ];
    }
  return PathForRow(row, group);
}

static BOOL IsAnswer(NSString *command)
{
  for (size_t i = 0; i < sizeof kAnswers / sizeof kAnswers[0]; i++)
    {
      if ([command isEqualToString:[NSString stringWithUTF8String:kAnswers[i]]])
        {
          return YES;
        }
    }
  return NO;
}

static NSString *DialogForCommand(NSString *command)
{
  for (size_t i = 0; i < sizeof kDialogs / sizeof kDialogs[0]; i++)
    {
      if ([command isEqualToString:[NSString stringWithUTF8String:kDialogs[i].command]])
        {
          return [NSString stringWithUTF8String:kDialogs[i].dialog];
        }
    }
  return nil;
}

/* Whether a command does what its title says without any values.  The
   description lists them, optional ones with a question mark:
   {range?, on?: bool}.  Leaving out what it acts on means the selection, and
   leaving out "on" switches it.  Any other value is a choice (a color, a kind
   of chart), and without it the command would do nothing or guess. */
static BOOL NeedsNoValues(const GadEguiProgram *program, NSString *params)
{
  static NSSet *targets;
  NSString *key = nil;
  NSUInteger start = 1, depth = 0;
  BOOL quoted = NO;

  if (targets == nil)
    {
      targets = [NSSet setWithArray:@[ @"on", @"range", @"sheet", @"cell", @"rows", @"cols",
        @"column", @"table", @"at", @"by", @"level", @"count", @"sticky", @"window", @"doc",
        @"index", @"clear" ]];
    }
  if (![params hasPrefix:@"{"])
    {
      return NO;
    }
  for (NSUInteger i = 0; i < [params length]; i++)
    {
      unichar c = [params characterAtIndex:i];
      if (c == '"' && depth > 0)
        {
          quoted = !quoted;
        }
      if (quoted)
        {
          continue;
        }
      depth += c == '{' || c == '[' || c == '(';
      depth -= c == '}' || c == ']' || c == ')';
      if ((c == ',' && depth == 1) || depth == 0)
        {
          NSString *part = [params substringWithRange:NSMakeRange(start, i - start)];
          NSRange mark = [part rangeOfString:@"?"];
          if (depth == 0 && key == nil && [part length] == 0)
            {
              return YES;
            }
          key = mark.location == NSNotFound ? @"" : [part substringToIndex:mark.location];
          key = [key stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" \""]];
          if (![targets containsObject:key] && !(program->invokesByName && [key isEqualToString:@"ids"]))
            {
              return NO;
            }
          start = i + 1;
        }
      if (depth == 0)
        {
          return YES;
        }
    }
  return NO;
}

/* A ribbon command that needs a value (a font, a color) has its own control in
   the ribbon and cannot be a menu item. */
static BOOL CanRun(const GadEguiProgram *program, NSDictionary *row)
{
  NSString *command = Value(row, @"id", [NSString class]);
  NSString *params = Value(row, @"params", [NSString class]);
  unsigned keyval, mods;
  if (command == nil || IsAnswer(command))
    {
      return NO;
    }
  if (GadEguiShortcut(row, &keyval, &mods) || DialogForCommand(command) != nil)
    {
      return YES;
    }
  /* WordCraft puts warnings behind the values: {} - deletes the template. */
  return [row objectForKey:@"location"] != nil
      ? [params isEqualToString:@"{}"] || [params isEqualToString:@"{\"value\"?: bool}"]
      : ([row objectForKey:@"tab"] != nil && [params isEqualToString:@""]) || NeedsNoValues(program, params);
}

/* Brackets and the like are on no key of their own on many keyboards, so that
   pressing them for the user fails there. */
static BOOL HasHardShortcut(NSDictionary *row)
{
  unsigned keyval, mods;
  return GadEguiShortcut(row, &keyval, &mods) && keyval > 0x20 && keyval <= 0x7e
      && ![[NSCharacterSet alphanumericCharacterSet] characterIsMember:(unichar)keyval];
}

static GadNode *NewItem(NSDictionary *row, NSString *label)
{
  GadNode *node = gad_node_new();
  unsigned keyval, mods;
  if (node == NULL)
    {
      return NULL;
    }
  if ([label isEqualToString:@"---"])
    {
      node->separator = 1;
      return node;
    }
  node->title = strdup([label UTF8String]);
  node->enabled = Flag(row, @"enabled");
  node->state = Flag(row, @"mixed") ? -1 : Flag(row, @"checked");
  if (GadEguiShortcut(row, &keyval, &mods))
    {
      gad_node_set_accel(node, keyval, mods);
      /* F5 and Shift+Delete are the same keys on this desktop; the program
         takes them itself. */
      node->key_is_own = keyval > 0x7e && !(mods & GAD_GDK_CONTROL_MASK);
      /* A letter alone chooses a tool in SolveCraft.  Taken from the whole
         window, it could not be typed into its fields any more. */
      if (keyval <= 0x7e && (mods & ~GAD_GDK_SHIFT_MASK) == 0)
        {
          node->key_is_own = 1;
        }
    }
  node->widget = (__bridge_retained void *)row;
  node->widget_free = ReleaseRow;
  return node;
}

/* The rows of a ribbon as rows of menus: in the order of the ribbon's tabs
   and with a line between groups.  The commands come sorted by subject, not
   by place, so that a tab's groups are spread over the list.

   Commands at other places are left out: tabs that show only while a table or
   a picture is selected, keys for moving the caret, what only automation asks
   for. */
static NSArray *MenuRowsForCommands(const GadEguiProgram *program, NSArray *commands)
{
  NSMutableArray *rows = [NSMutableArray array];

  for (const char *const *name = program->tabs; *name != NULL; name++)
    {
      NSString *tab = [NSString stringWithUTF8String:*name];
      NSMutableArray *names = [NSMutableArray array];
      NSMutableDictionary *groups = [NSMutableDictionary dictionary];
      for (NSDictionary *row in commands)
        {
          NSString *group;
          NSArray *path = [row isKindOfClass:[NSDictionary class]] ? PlaceForCommand(program, row, &group) : nil;
          NSMutableDictionary *item;
          if (![[path firstObject] isEqual:tab] || !CanRun(program, row))
            {
              continue;
            }
          if (![names containsObject:group])
            {
              [names addObject:group];
              [groups setObject:[NSMutableArray array] forKey:group];
            }
          item = [row mutableCopy];
          [item removeObjectForKey:@"location"];
          [item removeObjectForKey:@"menu"];
          [item setObject:path forKey:@"path"];
          [item setObject:@YES forKey:@"ribbon"];
          if (program->invokesByName && HasHardShortcut(row)
              && NeedsNoValues(program, Value(row, @"params", [NSString class])))
            {
              [item setObject:@YES forKey:@"byName"];
            }
          [[groups objectForKey:group] addObject:item];
        }
      for (NSString *group in names)
        {
          if (group != [names firstObject])
            {
              [rows addObject:@{ @"label" : @"---", @"path" : @[ tab ] }];
            }
          [rows addObjectsFromArray:[groups objectForKey:group]];
        }
    }
  return rows;
}

GadNode *GadEguiTreeForRows(const GadEguiProgram *program, NSArray *rows, NSArray *states)
{
  GadNode *root;

  if (![rows isKindOfClass:[NSArray class]] || (root = gad_node_new()) == NULL)
    {
      return NULL;
    }
  root->has_submenu = 1;
  if (program->pathRows)
    {
      rows = RowsForPaths(rows, [states count] > SOUND_COMMANDS ? [states objectAtIndex:SOUND_COMMANDS] : nil);
    }
  rows = RowsWithMarks(program, rows, states);
  if (program->ribbon)
    {
      rows = MenuRowsForCommands(program, rows);
    }
  for (NSDictionary *row in rows)
    {
      NSString *group;
      NSArray *path = [row isKindOfClass:[NSDictionary class]] ? PathForRow(row, &group) : nil;
      NSString *label = path ? Value(row, @"label", [NSString class]) : nil;
      GadNode *parent = root;
      GadNode *node;
      if (label == nil)
        {
          continue;
        }
      for (NSString *title in path)
        {
          if (parent != NULL && [title isKindOfClass:[NSString class]])
            {
              parent = Submenu(parent, title);
            }
        }
      node = parent != NULL ? NewItem(row, label) : NULL;
      if (node == NULL)
        {
          gad_node_free(root);
          return NULL;
        }
      gad_node_add_child(parent, node);
    }
  if (root->nchildren == 0)
    {
      gad_node_free(root);
      return NULL;
    }
  return root;
}

GadEguiRoute GadEguiRouteForRow(NSDictionary *row)
{
  unsigned keyval, mods;
  /* PhotoCraft lets only the person at the window open and save files: over
     the control server its file.* commands are refused, so that automation
     cannot choose paths.  Here a person did choose the item, and the file
     dialog that follows is theirs, so the choice is passed on as what it is,
     input to the window. */
  BOOL file = [Value(row, @"id", [NSString class]) hasPrefix:@"file."];
  /* A ribbon command run by name acts at once with default values, where the
     same command by its shortcut asks the user in a dialog. */
  if (Flag(row, @"byName"))
    {
      return GadEguiRunCommand;
    }
  if (Flag(row, @"ribbon") && DialogForCommand(Value(row, @"id", [NSString class])) != nil)
    {
      return GadEguiRunCommand;
    }
  if ((file || Flag(row, @"ribbon")) && GadEguiShortcut(row, &keyval, &mods))
    {
      return GadEguiPressKeys;
    }
  return file && !Flag(row, @"ribbon") ? GadEguiOpenMenu : GadEguiRunCommand;
}

NSDictionary *GadEguiRunRequest(const GadEguiProgram *program, NSDictionary *row)
{
  NSString *identifier = Value(row, @"id", [NSString class]);
  NSString *command = Value(row, @"command", [NSString class]);
  NSString *place = Value(row, @"invoke", [NSString class]);
  NSDictionary *params;
  if (place != nil)
    {
      return @{ @"method" : @"ui.menu.invoke", @"params" : @{ @"path" : place } };
    }
  if (program->invokesByName)
    {
      return @{ @"method" : @"ui.menu.invoke", @"params" : @{ @"command" : identifier } };
    }
  if (program->ribbon)
    {
      NSString *dialog = DialogForCommand(identifier);
      return dialog ? @{ @"method" : @"ui.dialog", @"params" : @{ @"name" : dialog } }
                    : @{ @"method" : @"engine.execute", @"params" : @{ @"command" : identifier } };
    }
  if (identifier == nil && command == nil)
    {
      return nil;
    }
  /* A filter would otherwise hold its reply back until it is done. */
  params = identifier ? @{ @"id" : identifier, @"wait" : @NO }
                      : @{ @"command" : command, @"params" : [row objectForKey:@"params"] ?: [NSNull null] };
  return @{ @"method" : @"ui.menu.invoke", @"params" : params };
}
