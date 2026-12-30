/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * GWProjectLabel - marks a project's folder with a colored label by the
 * result of its build, so the file manager shows it.
 */

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, GWBuildResult) {
    GWBuildResultFailed,   /* the build, the installation or the launch: red */
    GWBuildResultBuilt,    /* built, but not launched: yellow */
    GWBuildResultLaunched  /* built and launched: green */
};

@interface GWProjectLabel : NSObject

/* Labels folder through dsutil, the file manager's command line tool. NO
 * with the reason when the tool is missing or reports a failure; a system
 * with another file manager has no such tool and shows no label. */
+ (BOOL)labelFolder:(NSString *)folder
          forResult:(GWBuildResult)result
              error:(NSString **)error;

@end
