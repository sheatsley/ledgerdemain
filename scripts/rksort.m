// Tries ordering Reminders sections with Apple's private ReminderKit, on a
// scratch list, before Ledgerdemain does it (see docs/sections.md). It makes
// the list ledgerdemain-spike with sections charlie, alpha and bravo (in that
// order, if they are missing), then saves a new section order and prints the
// order ReminderKit reads back. It never touches another list; delete the
// scratch list afterwards. Needs Reminders access (for the terminal app).
//
//   rksort [objectids|uuids|strings] [asc|desc]
//
// The first argument is the type of the IDs in the order (ReminderKit only
// says "NSArray"); the second sorts A to Z or Z to A. Build it like
// scripts/rkspike.m (same Info.plist), then run:
//
//   clang -fobjc-arc -framework Foundation -framework EventKit \
//     -Wl,-sectcreate,__TEXT,__info_plist,/tmp/rkspike-Info.plist \
//     scripts/rksort.m -o /tmp/rksort && /tmp/rksort
#import <Foundation/Foundation.h>
#import <EventKit/EventKit.h>
#import <objc/runtime.h>
#import <dlfcn.h>

@interface NSObject (RK)
- (instancetype)initUserInteractive:(BOOL)interactive;
- (instancetype)initWithStore:(NSObject *)store;
+ (NSObject *)objectIDWithUUID:(NSUUID *)uuid;
- (NSObject *)remObjectID;
- (NSObject *)objectID;
- (NSUUID *)uuid;
- (NSString *)displayName;
- (NSObject *)storage;
- (NSObject *)fetchListWithObjectID:(NSObject *)objectID error:(NSError **)error;
- (NSArray *)fetchListSectionsInList:(NSObject *)list error:(NSError **)error;
- (NSObject *)updateList:(NSObject *)list;
- (NSObject *)sectionsContextChangeItem;
- (NSObject *)addListSectionWithDisplayName:(NSString *)name toListSectionContextChangeItem:(NSObject *)item;
- (void)setUnsavedSectionIDsOrdering:(NSArray *)ordering;
- (void)setShouldUpdateSectionsOrdering:(BOOL)update;
- (BOOL)saveSynchronouslyWithError:(NSError **)error;
@end

#define RK(name) ((NSObject *)[NSClassFromString(name) alloc])

static void die(NSString *what, NSError *err) {
    fprintf(stderr, "FAIL: %s%s%s\n", what.UTF8String, err ? ": " : "", err ? err.description.UTF8String : "");
    exit(1);
}

static NSObject *objIDOf(NSObject *o) {
    if ([o respondsToSelector:@selector(remObjectID)]) return [o remObjectID];
    @try { return [o objectID]; } @catch (id e) { return nil; }
}

// Prints the selectors of an object's classes whose name holds "order".
static void dumpOrdering(const char *label, NSObject *obj) {
    if (!obj) return;
    printf("  %s (%s):\n", label, class_getName([obj class]));
    for (Class c = [obj class]; c && c != [NSObject class]; c = class_getSuperclass(c)) {
        unsigned n = 0; Method *m = class_copyMethodList(c, &n);
        for (unsigned i = 0; i < n; i++) {
            NSString *s = NSStringFromSelector(method_getName(m[i]));
            if ([s localizedCaseInsensitiveContainsString:@"order"]) printf("    %s %s\n", class_getName(c), s.UTF8String);
        }
        free(m);
    }
}

// Prints any stored section order the list will give by these names.
static void dumpStoredOrder(NSObject *list) {
    NSArray *keys = @[@"sectionIDsOrdering", @"sectionsOrdering", @"sectionIDsMergeableOrdering",
                      @"sectionIDsOrderingAsData", @"sectionIDsOrderingData", @"unsavedSectionIDsOrdering"];
    for (NSObject *obj in @[list, [list storage] ?: [NSNull null]]) {
        if (obj == (id)[NSNull null]) continue;
        for (NSString *key in keys) {
            if (![obj respondsToSelector:NSSelectorFromString(key)]) continue;
            id value = nil;
            @try { value = [obj valueForKey:key]; } @catch (id e) { continue; }
            printf("  stored %s.%s = %s\n", class_getName([obj class]), key.UTF8String,
                   [[value description] stringByReplacingOccurrencesOfString:@"\n" withString:@" "].UTF8String);
        }
    }
}

static NSArray *fetchSections(NSObject *view, NSObject *list) {
    NSError *err = nil;
    NSArray *sections = [view fetchListSectionsInList:list error:&err];
    if (!sections) die(@"fetch sections", err);
    return sections;
}

static void printOrder(const char *label, NSArray *sections) {
    printf("%s:", label);
    for (NSObject *s in sections) printf(" %s", [s displayName].UTF8String);
    printf("\n");
}

int main(int argc, const char **argv) { @autoreleasepool {
    NSString *kind = argc > 1 ? @(argv[1]) : @"objectids";
    BOOL descending = argc > 2 && strcmp(argv[2], "desc") == 0;
    if (![@[@"objectids", @"uuids", @"strings"] containsObject:kind]) die(@"usage: rksort [objectids|uuids|strings] [asc|desc]", nil);
    NSString *listName = @"ledgerdemain-spike";
    NSArray *names = @[@"charlie", @"alpha", @"bravo"];
    NSError *err = nil;

    EKEventStore *ek = [EKEventStore new];
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    __block BOOL granted = NO;
    [ek requestFullAccessToRemindersWithCompletion:^(BOOL ok, NSError *e) { granted = ok; dispatch_semaphore_signal(sem); }];
    dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
    if (!granted) die(@"Reminders access denied", nil);

    EKCalendar *cal = nil;
    for (EKCalendar *c in [ek calendarsForEntityType:EKEntityTypeReminder]) if ([c.title isEqualToString:listName]) cal = c;
    if (!cal) {
        cal = [EKCalendar calendarForEntityType:EKEntityTypeReminder eventStore:ek];
        cal.title = listName;
        cal.source = ek.defaultCalendarForNewReminders.source;
        if (![ek saveCalendar:cal commit:YES error:&err]) die(@"create scratch list", err);
    }

    if (!dlopen("/System/Library/PrivateFrameworks/ReminderKit.framework/ReminderKit", RTLD_NOW)) die(@"dlopen ReminderKit", nil);
    NSObject *store = [RK(@"REMStore") initUserInteractive:YES];
    NSObject *listID = [NSClassFromString(@"REMList") objectIDWithUUID:[[NSUUID alloc] initWithUUIDString:cal.calendarIdentifier]];
    NSObject *list = [store fetchListWithObjectID:listID error:&err];
    if (!list) die(@"map calendarIdentifier -> REMList", err);
    NSObject *view = [RK(@"REMListSectionsDataView") initWithStore:store];

    printf("Selectors with \"order\":\n");
    dumpOrdering("list", list);
    dumpOrdering("list storage", [list storage]);
    NSObject *probe = [[RK(@"REMSaveRequest") initWithStore:store] updateList:list];
    dumpOrdering("list change item", probe);
    dumpOrdering("sections context", [probe sectionsContextChangeItem]);
    dumpOrdering("section", fetchSections(view, list).firstObject);

    // The scratch sections, created one save at a time so they start unsorted.
    for (NSString *name in names) {
        BOOL found = NO;
        for (NSObject *s in fetchSections(view, list)) if ([[s displayName] isEqualToString:name]) found = YES;
        if (found) continue;
        NSObject *req = [RK(@"REMSaveRequest") initWithStore:store];
        NSObject *ctx = [[req updateList:list] sectionsContextChangeItem];
        if (!ctx) die(@"list has no sections context (is the list in iCloud?)", nil);
        [req addListSectionWithDisplayName:name toListSectionContextChangeItem:ctx];
        if (![req saveSynchronouslyWithError:&err]) die([@"create section " stringByAppendingString:name], err);
        list = [store fetchListWithObjectID:listID error:&err];
    }

    NSArray *before = fetchSections(view, list);
    printOrder("Read order before", before);
    dumpStoredOrder(list);

    NSArray *sorted = [before sortedArrayUsingComparator:^NSComparisonResult(NSObject *a, NSObject *b) {
        NSComparisonResult r = [[a displayName] localizedStandardCompare:[b displayName]];
        return descending ? -r : r;
    }];
    NSMutableArray *ids = [NSMutableArray array];
    for (NSObject *s in sorted) {
        NSObject *oid = objIDOf(s);
        if ([kind isEqualToString:@"objectids"]) [ids addObject:oid];
        else if ([kind isEqualToString:@"uuids"]) [ids addObject:[oid uuid]];
        else [ids addObject:[[oid uuid] UUIDString]];
    }
    printOrder(descending ? "Saving Z to A as" : "Saving A to Z as", sorted);
    printf("  (as %s)\n", kind.UTF8String);

    NSObject *req = [RK(@"REMSaveRequest") initWithStore:store];
    NSObject *ctx = [[req updateList:list] sectionsContextChangeItem];
    if (![ctx respondsToSelector:@selector(setUnsavedSectionIDsOrdering:)]) die(@"the sections context lacks setUnsavedSectionIDsOrdering: (see the selectors above)", nil);
    @try {
        [ctx setUnsavedSectionIDsOrdering:ids];
        if ([ctx respondsToSelector:@selector(setShouldUpdateSectionsOrdering:)]) [ctx setShouldUpdateSectionsOrdering:YES];
        if (![req saveSynchronouslyWithError:&err]) die(@"save the section order", err);
    } @catch (NSException *e) {
        die([NSString stringWithFormat:@"ReminderKit raised %@: %@", e.name, e.reason], nil);
    }

    [NSThread sleepForTimeInterval:1];
    list = [store fetchListWithObjectID:listID error:&err];
    printOrder("Read order after", fetchSections(view, list));
    dumpStoredOrder(list);
    printf("Saved. Now look at %s in Reminders on this Mac and your iPhone: the sections should read %s.\n",
           listName.UTF8String, descending ? "charlie, bravo, alpha" : "alpha, bravo, charlie");
    return 0;
} }
