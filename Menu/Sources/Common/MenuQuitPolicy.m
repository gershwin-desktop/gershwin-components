/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuQuitPolicy.h"

NSString *const MenuQuitAddedMenuMarker = @"io.github.gershwin-desktop.Menu.AddedQuitMenu";

static NSString *PlainLabel(NSString *label)
{
    NSMutableString *s = [[label lowercaseString] mutableCopy];
    [s replaceOccurrencesOfString:@"_" withString:@"" options:0 range:NSMakeRange(0, [s length])];
    [s replaceOccurrencesOfString:@"&" withString:@"" options:0 range:NSMakeRange(0, [s length])];
    NSString *trimmed = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([trimmed hasSuffix:@"…"]) {
        trimmed = [trimmed substringToIndex:[trimmed length] - 1];
    } else if ([trimmed hasSuffix:@"..."]) {
        trimmed = [trimmed substringToIndex:[trimmed length] - 3];
    }
    return [trimmed stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

BOOL MenuQuitLabelMeansQuit(NSString *label)
{
    if ([label length] == 0) {
        return NO;
    }
    static NSSet *words = nil;
    if (words == nil) {
        words = [[NSSet alloc] initWithObjects:@"quit", @"exit", @"beenden", @"quitter",
                 @"salir", @"esci", @"sair", @"afsluiten", @"avsluta", @"afslut",
                 @"avslutt", @"lopeta", @"zakończ", @"ukončit", @"kilépés", @"çık",
                 @"çıkış", @"выход", @"выйти", @"終了", @"退出", @"종료", nil];
    }
    NSString *plain = PlainLabel(label);
    if ([words containsObject:plain]) {
        return YES;
    }
    /* "Quit Gimp", "Gimp beenden": the word and the program's name.  Only
       Quit takes a name after it; "Exit Full Screen" is not quitting. */
    if ([plain hasPrefix:@"quit "]) {
        return YES;
    }
    NSRange space = [plain rangeOfString:@" " options:NSBackwardsSearch];
    if (space.location != NSNotFound
        && [@[ @"beenden", @"afsluiten", @"avsluta", @"afslut", @"lopeta" ]
              containsObject:[plain substringFromIndex:NSMaxRange(space)]]) {
        return YES;
    }
    return NO;
}

BOOL MenuQuitItemIsQuit(NSMenuItem *item)
{
    if ([item isSeparatorItem]) {
        return NO;
    }
    if (MenuQuitLabelMeansQuit([item title])) {
        return YES;
    }
    id represented = [item representedObject];
    if ([represented isKindOfClass:[NSString class]]) {
        NSString *action = [(NSString *)represented lowercaseString];
        if ([action isEqualToString:@"app.quit"] || [action isEqualToString:@"unity.-quit"]
            || [action hasSuffix:@".quit"]) {
            return YES;
        }
    }
    NSUInteger mods = [item keyEquivalentModifierMask];
    if ([[[item keyEquivalent] lowercaseString] isEqualToString:@"q"]
        && (mods & (NSCommandKeyMask | NSControlKeyMask)) != 0
        && (mods & NSShiftKeyMask) == 0
        && ![[item keyEquivalent] isEqualToString:@"Q"]) {
        return YES;
    }
    return NO;
}

static BOOL MenuHasQuit(NSMenu *menu, NSUInteger depth)
{
    if (menu == nil || depth > 8) {
        return NO;
    }
    for (NSMenuItem *item in [menu itemArray]) {
        if (depth == 0 && ([[item title] isEqualToString:@"⌘"]
                           || [[item representedObject] isEqual:MenuQuitAddedMenuMarker])) {
            continue;
        }
        if (MenuQuitItemIsQuit(item)) {
            return YES;
        }
        if ([item hasSubmenu] && MenuHasQuit([item submenu], depth + 1)) {
            return YES;
        }
    }
    return NO;
}

BOOL MenuQuitMenuHasQuit(NSMenu *menu)
{
    return MenuHasQuit(menu, 0);
}

BOOL MenuQuitSkipsApplication(NSString *instanceName, NSString *className)
{
    static NSSet *names = nil;
    if (names == nil) {
        names = [[NSSet alloc] initWithObjects:@"xterm", @"uxterm", @"rxvt", @"urxvt",
                 @"rxvt-unicode", @"kitty", @"alacritty", @"konsole", @"gnome-terminal",
                 @"gnome-terminal-server", @"org.gnome.terminal", @"org.gnome.console",
                 @"kgx", @"xfce4-terminal", @"mate-terminal", @"lxterminal", @"qterminal",
                 @"terminator", @"tilix", @"com.gexperts.tilix", @"st", @"st-256color",
                 @"sakura", @"terminology", @"foot", @"footclient", @"wezterm",
                 @"org.wezfurlong.wezterm", @"guake", @"tilda", @"yakuake",
                 @"cool-retro-term", @"eterm", @"aterm", @"mlterm", @"roxterm",
                 @"deepin-terminal", @"io.elementary.terminal", @"ptyxis", @"blackbox",
                 @"com.raggesilver.blackbox", @"terminal", @"emacs", nil];
    }
    for (NSString *name in @[ instanceName ?: @"", className ?: @"" ]) {
        NSString *lower = [name lowercaseString];
        if ([lower length] == 0) {
            continue;
        }
        if ([names containsObject:lower] || [lower hasPrefix:@"emacs"]
            || [lower hasSuffix:@"-terminal"] || [lower hasSuffix:@".terminal"]) {
            return YES;
        }
    }
    return NO;
}

BOOL MenuQuitAddsMenuForRecord(NSDictionary *record)
{
    if (![record isKindOfClass:[NSDictionary class]] || [[record objectForKey:@"gnustep"] boolValue]) {
        return NO;
    }
    return [MenuQuitFallbackName(record) length] > 0;
}

BOOL MenuQuitAddsQuitForRecord(NSDictionary *record)
{
    if (!MenuQuitAddsMenuForRecord(record)) {
        return NO;
    }
    return !MenuQuitSkipsApplication([record objectForKey:@"instance"],
                                     [record objectForKey:@"class"]);
}

BOOL MenuQuitAddedQuitTakesKey(NSDictionary *record, BOOL programHasMenus)
{
    if (programHasMenus) {
        return MenuQuitAddsQuitForRecord(record);
    }
    return MenuQuitAddsMenuForRecord(record);
}

BOOL MenuQuitMenuHasProgramMenus(NSMenu *menu)
{
    for (NSMenuItem *item in [menu itemArray]) {
        if ([[item title] isEqualToString:@"\u2318"]
            || [[item representedObject] isEqual:MenuQuitAddedMenuMarker]) {
            continue;
        }
        return YES;
    }
    return NO;
}

/* A class written as a reverse domain name ("com.anthropic.Claude",
   "org.gnome.Nautilus") names the program in its last part.  The first
   part is a domain (lowercase letters only), so "Gimp-3.0" is not one. */
static NSString *ReverseDomainProgram(NSString *className)
{
    NSArray *parts = [className componentsSeparatedByString:@"."];
    if ([parts count] < 3) {
        return nil;
    }
    NSCharacterSet *lower = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz"];
    NSString *domain = [parts objectAtIndex:0];
    if ([domain length] == 0
        || [[domain stringByTrimmingCharactersInSet:lower] length] != 0) {
        return nil;
    }
    NSCharacterSet *letters = [NSCharacterSet letterCharacterSet];
    for (NSString *part in parts) {
        if ([part length] == 0 || [part rangeOfString:@" "].location != NSNotFound) {
            return nil;
        }
    }
    NSString *last = [parts lastObject];
    if (![letters characterIsMember:[last characterAtIndex:0]]) {
        return nil;
    }
    return last;
}

NSString *MenuQuitApplicationName(NSString *className)
{
    if ([className length] == 0) {
        return nil;
    }
    NSString *program = ReverseDomainProgram(className);
    if (program != nil) {
        className = program;
    }
    /* Wine names a program's windows after its executable. */
    if ([[[className pathExtension] lowercaseString] isEqualToString:@"exe"]
        && [className length] > 4) {
        className = [className stringByDeletingPathExtension];
    }
    NSString *spaced = [[className stringByReplacingOccurrencesOfString:@"-" withString:@" "]
                         stringByReplacingOccurrencesOfString:@"_" withString:@" "];
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *word in [spaced componentsSeparatedByString:@" "]) {
        if ([word length] == 0) {
            continue;
        }
        [words addObject:[[[word substringToIndex:1] uppercaseString]
                           stringByAppendingString:[word substringFromIndex:1]]];
    }
    return [words componentsJoinedByString:@" "];
}

NSArray *MenuQuitWindowsToClose(NSArray *records, NSDictionary *front)
{
    NSMutableArray *result = [NSMutableArray array];
    if (front == nil) {
        return result;
    }
    pid_t pid = (pid_t)[[front objectForKey:@"pid"] intValue];
    NSString *machine = [front objectForKey:@"machine"];
    NSString *className = [front objectForKey:@"class"];
    if (pid <= 0 && [className length] == 0) {
        return result;
    }
    for (NSDictionary *record in records) {
        NSString *otherMachine = [record objectForKey:@"machine"];
        if (!((machine == nil && otherMachine == nil) || [machine isEqual:otherMachine])) {
            continue;
        }
        if (pid > 0) {
            if ([[record objectForKey:@"pid"] intValue] != pid) {
                continue;
            }
        } else if (![className isEqual:[record objectForKey:@"class"]]) {
            continue;
        }
        if ([[record objectForKey:@"transient"] boolValue]
            || ![[record objectForKey:@"deletable"] boolValue]) {
            continue;
        }
        [result addObject:[record objectForKey:@"window"]];
    }
    return result;
}

NSMenuItem *MenuQuitFirstApplicationMenuItem(NSMenu *bar)
{
    for (NSMenuItem *item in [bar itemArray]) {
        if ([[item title] isEqualToString:@"⌘"]
            || [[item representedObject] isEqual:MenuQuitAddedMenuMarker]) {
            continue;
        }
        return [item hasSubmenu] ? item : nil;
    }
    return nil;
}

static NSString *NameKey(NSString *name)
{
    return [[[name componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]
             componentsJoinedByString:@""] lowercaseString];
}

BOOL MenuQuitTitleNamesApplication(NSString *title, NSArray *names)
{
    NSString *key = NameKey(title);
    if ([key length] == 0) {
        return NO;
    }
    for (NSString *name in names) {
        if ([name isKindOfClass:[NSString class]] && [NameKey(name) isEqualToString:key]) {
            return YES;
        }
    }
    return NO;
}

static NSDictionary *Taken(NSMenuItem *item, NSMenu *menu, NSInteger index)
{
    return @{ @"item": item, @"menu": menu, @"index": @(index), @"title": [item title] ?: @"",
              @"key": [item keyEquivalent] ?: @"", @"modifiers": @([item keyEquivalentModifierMask]) };
}

NSArray *MenuQuitTakeQuitFromMenu(NSMenu *menu)
{
    NSArray *items = [menu itemArray];
    NSInteger quitIndex = -1;
    for (NSUInteger i = 0; i < [items count]; i++) {
        NSMenuItem *item = [items objectAtIndex:i];
        if (![item hasSubmenu] && MenuQuitItemIsQuit(item)) {
            quitIndex = (NSInteger)i;
            break;
        }
    }
    if (quitIndex < 0) {
        return nil;
    }
    NSMutableArray *taken = [NSMutableArray array];
    NSMenuItem *quit = [items objectAtIndex:quitIndex];
    [taken addObject:Taken(quit, menu, quitIndex)];
    [menu removeItemAtIndex:quitIndex];

    /* A separator before Quit kept apart the items above it from Quit. */
    if (quitIndex > 0 && [[menu itemAtIndex:quitIndex - 1] isSeparatorItem]
        && (quitIndex == [menu numberOfItems] || [[menu itemAtIndex:quitIndex] isSeparatorItem])) {
        NSMenuItem *separator = [menu itemAtIndex:quitIndex - 1];
        [taken addObject:Taken(separator, menu, quitIndex - 1)];
        [menu removeItemAtIndex:quitIndex - 1];
    }
    return taken;
}

BOOL MenuQuitGiveQuitKey(NSMenuItem *quit)
{
    if ([[[quit keyEquivalent] lowercaseString] isEqualToString:@"q"]) {
        return NO;
    }
    [quit setKeyEquivalent:@"q"];
    [quit setKeyEquivalentModifierMask:NSCommandKeyMask];
    return YES;
}

void MenuQuitPutBack(NSArray *taken)
{
    if ([taken count] == 0) {
        return;
    }
    NSDictionary *first = [taken objectAtIndex:0];
    NSMenu *home = [first objectForKey:@"menu"];
    for (NSDictionary *entry in taken) {
        NSMenuItem *item = [entry objectForKey:@"item"];
        [[item menu] removeItem:item];
        [item setTitle:[entry objectForKey:@"title"]];
        if (![item isSeparatorItem]) {
            [item setKeyEquivalent:[entry objectForKey:@"key"]];
            [item setKeyEquivalentModifierMask:[[entry objectForKey:@"modifiers"] unsignedIntegerValue]];
        }
    }
    for (NSMenuItem *item in [home itemArray]) {
        if (![item hasSubmenu] && MenuQuitItemIsQuit(item)) {
            return;
        }
    }
    for (NSDictionary *entry in [taken reverseObjectEnumerator]) {
        NSMenuItem *item = [entry objectForKey:@"item"];
        NSInteger index = MIN([[entry objectForKey:@"index"] integerValue], [home numberOfItems]);
        [home insertItem:item atIndex:index];
    }
}

NSString *MenuQuitFoldedName(NSString *name)
{
    if (![name isKindOfClass:[NSString class]]) {
        return @"";
    }
    NSMutableString *folded = [NSMutableString stringWithCapacity:[name length]];
    for (NSUInteger i = 0; i < [name length]; i++) {
        unichar c = [name characterAtIndex:i];
        if (c != ' ' && c != '-' && c != '_') {
            [folded appendFormat:@"%C", c];
        }
    }
    return [folded lowercaseString];
}

NSArray *MenuQuitClassHintsInInfo(NSDictionary *info)
{
    id value = [info isKindOfClass:[NSDictionary class]] ? [info objectForKey:@"GSX11WindowClass"] : nil;
    if ([value isKindOfClass:[NSString class]]) {
        return @[ value ];
    }
    NSMutableArray *hints = [NSMutableArray array];
    if ([value isKindOfClass:[NSArray class]]) {
        for (id hint in value) {
            if ([hint isKindOfClass:[NSString class]]) {
                [hints addObject:hint];
            }
        }
    }
    return hints;
}

NSDictionary *MenuQuitBundleNamesByClass(NSDictionary *appList, NSDictionary *hintsByPath)
{
    NSMutableDictionary *map = [NSMutableDictionary dictionary];
    /* Sorted, so which of two alike bundles keeps a class does not depend
       on hash order. */
    NSArray *keys = [[appList allKeys] sortedArrayUsingSelector:@selector(compare:)];
    for (id key in keys) {
        id path = [appList objectForKey:key];
        if (![key isKindOfClass:[NSString class]] || ![path isKindOfClass:[NSString class]]
            || ![[key pathExtension] isEqualToString:@"app"]) {
            continue;
        }
        NSString *name = [key stringByDeletingPathExtension];
        NSMutableArray *classes = [NSMutableArray arrayWithObject:name];
        NSArray *hints = [hintsByPath objectForKey:path];
        if ([hints isKindOfClass:[NSArray class]]) {
            [classes addObjectsFromArray:hints];
        }
        for (NSString *class in classes) {
            NSString *folded = MenuQuitFoldedName(class);
            if ([folded length] > 0 && [map objectForKey:folded] == nil) {
                [map setObject:name forKey:folded];
            }
        }
    }
    return map;
}

NSString *MenuQuitBundleNameForWindow(NSString *instanceName, NSString *className,
                                      NSDictionary *namesByClass)
{
    for (NSString *name in @[ className ?: @"", instanceName ?: @"" ]) {
        NSString *folded = MenuQuitFoldedName(name);
        NSString *bundle = [folded length] > 0 ? [namesByClass objectForKey:folded] : nil;
        if (bundle != nil) {
            return bundle;
        }
    }
    return nil;
}

BOOL MenuQuitNameIsGeneric(NSString *name)
{
    NSString *lower = [[name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]
                        lowercaseString];
    if ([lower length] == 0) {
        return YES;
    }
    /* Java's toolkit names every window after its own classes. */
    if ([lower hasPrefix:@"sun-awt-"] || [lower hasPrefix:@"java-lang-"]) {
        return YES;
    }
    static NSSet *generic = nil;
    if (generic == nil) {
        generic = [[NSSet alloc] initWithObjects:@"java", @"javaw", @"python", @"python2",
                   @"python3", @"pypy", @"pypy3", @"perl", @"ruby", @"node", @"nodejs", @"electron",
                   @"wine", @"wine64", @"wine-preloader", @"wine64-preloader", @"wineserver",
                   @"mono", @"dotnet", @"sh", @"bash", @"zsh", @"dash", @"ksh", @"tclsh", @"wish",
                   @"lua", @"php", @"qemu", @"env", @"unknown", nil];
    }
    if ([generic containsObject:lower]) {
        return YES;
    }
    /* python3.13, ruby3.3, lua5.4: an interpreter with its version. */
    NSCharacterSet *digits = [NSCharacterSet characterSetWithCharactersInString:@"0123456789."];
    NSRange versionStart = [lower rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet]];
    if (versionStart.location != NSNotFound && versionStart.location > 0
        && [[[lower substringFromIndex:versionStart.location]
              stringByTrimmingCharactersInSet:digits] length] == 0
        && [generic containsObject:[lower substringToIndex:versionStart.location]]) {
        return YES;
    }
    return NO;
}

NSString *MenuQuitTitleProgramPart(NSString *title)
{
    NSString *trimmed = [title stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if ([trimmed length] == 0) {
        return nil;
    }
    /* "Document - Program", "Page \u2014 Program", "Program | Page" is rarer. */
    for (NSString *separator in @[ @" - ", @" \u2014 ", @" \u2013 " ]) {
        NSRange range = [trimmed rangeOfString:separator options:NSBackwardsSearch];
        if (range.location != NSNotFound) {
            trimmed = [trimmed substringFromIndex:NSMaxRange(range)];
            break;
        }
    }
    trimmed = [trimmed stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    /* A long title is a document's or a page's, not a name. */
    if ([trimmed length] == 0 || [trimmed length] > 32) {
        return nil;
    }
    return trimmed;
}

NSString *MenuQuitFallbackName(NSDictionary *record)
{
    if (![record isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    for (NSString *key in @[ @"class", @"instance", @"executable" ]) {
        NSString *value = [record objectForKey:key];
        if (![value isKindOfClass:[NSString class]]) {
            continue;
        }
        if ([key isEqualToString:@"executable"]) {
            value = [value lastPathComponent];
        }
        NSString *bare = [[[value pathExtension] lowercaseString] isEqualToString:@"exe"]
                         ? [value stringByDeletingPathExtension] : value;
        if (!MenuQuitNameIsGeneric(bare)) {
            NSString *name = MenuQuitApplicationName(value);
            if ([name length] > 0) {
                return name;
            }
        }
    }
    NSString *title = [record objectForKey:@"title"];
    return [title isKindOfClass:[NSString class]] ? MenuQuitTitleProgramPart(title) : nil;
}

NSMenuItem *MenuQuitItemWithProgramTitle(NSMenu *menu, NSString *title, NSArray *taken)
{
    if (menu == nil || [title length] == 0) {
        return nil;
    }
    for (NSMenuItem *item in [menu itemArray]) {
        if (![item isSeparatorItem] && [[item title] isEqualToString:title]) {
            return item;
        }
    }
    for (NSDictionary *entry in taken) {
        NSMenuItem *item = [entry objectForKey:@"item"];
        if ([entry objectForKey:@"menu"] == menu && ![item isSeparatorItem]
            && [[entry objectForKey:@"title"] isEqualToString:title]) {
            return item;
        }
    }
    return nil;
}

NSString *MenuQuitProgramTitleOfItem(NSMenuItem *item, NSArray *taken)
{
    for (NSDictionary *entry in taken) {
        if ([entry objectForKey:@"item"] == item) {
            return [entry objectForKey:@"title"];
        }
    }
    return [item title];
}

NSMenu *MenuQuitProgramMenuOfItem(NSMenuItem *item, NSArray *taken)
{
    for (NSDictionary *entry in taken) {
        if ([entry objectForKey:@"item"] == item) {
            return [entry objectForKey:@"menu"];
        }
    }
    return [item menu];
}
