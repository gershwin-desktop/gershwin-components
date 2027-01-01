/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/**
 * What PanelInside.c, inside a Windows program, and BottlerPanel say to each
 * other: UTF-8 texts that each end with a zero byte, in turn a name and its
 * value, since a file name may hold any other character.
 *
 * Question: Mode (Open, Save or ChooseFolder), Title, Prompt (the label of
 * the button, with the mark of the keyboard), Folder (of this system), File (the
 * proposed name), FilterName and FilterPatterns (once for each filter, as
 * the program wrote them), FilterIndex (from 1), DefaultExtension, Multiple,
 * Overwrite and Window (of the X server).
 * Answer: Started (at once, no value), Result (OK, Cancel or Unavailable), Path (once for each file),
 * FilterIndex, Exists (the name was completed here, so the panel could not
 * ask about replacing that file) and at last End.
 */
@interface BTPanelExchange : NSObject
{
    NSMutableDictionary *_values;
    NSMutableArray *_filters;
}

/** Nil when the data is damaged or names no mode. */
- (id)initWithData:(NSData *)data;

/** For the file panel server. */
- (NSDictionary *)requestWithIdentifier:(NSString *)identifier processIdentifier:(int)pid;

/** The bytes for the program; a nil answer means no server answered. */
- (NSData *)dataForAnswer:(NSDictionary *)answer;

@end
