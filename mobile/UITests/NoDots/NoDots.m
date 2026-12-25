// Starts the app without the cloud's dots, as on a device with no Metal: the page keeps its gradient and everything on it.
// Inserted with DYLD_INSERT_LIBRARIES by OortUITests, never shipped. Only the app's own code is refused; the system's is not.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <dlfcn.h>

// The real one hands over what it returns: so does this one.
static id<MTLDevice> no_device(void) NS_RETURNS_RETAINED {
    Dl_info caller;
    if (dladdr(__builtin_return_address(0), &caller) && caller.dli_fname &&
        [@(caller.dli_fname).stringByResolvingSymlinksInPath hasPrefix:NSBundle.mainBundle.bundlePath.stringByResolvingSymlinksInPath]) {
        NSLog(@"oort dots: off");
        return nil;
    }
    return MTLCreateSystemDefaultDevice();
}

__attribute__((used)) static const struct { const void *a, *b; } interpose_device __attribute__((section("__DATA,__interpose"))) =
    { (const void *)&no_device, (const void *)&MTLCreateSystemDefaultDevice };
