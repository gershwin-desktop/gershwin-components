/* PackageManager's text comes from the framework's own Localizable.strings,
   whichever application (OnDemand, Build, a preference pane) uses it. */
#import <Foundation/Foundation.h>

#define PMLocalized(s) \
    NSLocalizedStringFromTableInBundle(s, nil, \
        [NSBundle bundleForClass:NSClassFromString(@"GWPackageManager")], nil)
