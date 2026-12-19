// Tries Ledgerdemain's ReminderKit calls on their own (see docs/sections.md):
// after a macOS update, running it is the quickest way to tell whether
// ReminderKit changed. It creates a scratch list, ledgerdemain-spike, and a
// reminder in it, puts the reminder in a section "octo/app" and reads it
// back. It never touches another list; delete the scratch list afterwards.
// Needs Reminders access (for the terminal app). Build and run on a Mac:
//
//   cat > /tmp/rkspike-Info.plist <<'EOF'
//   <?xml version="1.0" encoding="UTF-8"?>
//   <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
//   <plist version="1.0"><dict>
//   <key>CFBundleIdentifier</key><string>com.sheatsley.rkspike</string>
//   <key>CFBundleName</key><string>rkspike</string>
//   <key>NSRemindersFullAccessUsageDescription</key><string>Testing Reminders sections.</string>
//   <key>NSRemindersUsageDescription</key><string>Testing Reminders sections.</string>
//   </dict></plist>
//   EOF
//   clang -fobjc-arc -framework Foundation -framework EventKit \
//     -Wl,-sectcreate,__TEXT,__info_plist,/tmp/rkspike-Info.plist \
//     scripts/rkspike.m -o /tmp/rkspike && /tmp/rkspike
#import <Foundation/Foundation.h>
#import <EventKit/EventKit.h>
#import <objc/runtime.h>
#import <dlfcn.h>

@interface NSObject (RK)
- (instancetype)initUserInteractive:(BOOL)interactive;
- (instancetype)initWithStore:(NSObject *)store;
- (instancetype)initWithMemberIdentifier:(NSUUID *)member groupIdentifier:(NSUUID *)group isObsolete:(BOOL)obsolete modifiedOn:(NSDate *)date;
- (instancetype)initWithMemberships:(NSArray *)memberships;
+ (NSObject *)objectIDWithUUID:(NSUUID *)uuid;
- (NSObject *)remObjectID;
- (NSObject *)objectID;
- (NSUUID *)uuid;
- (NSString *)displayName;
- (NSObject *)fetchListWithObjectID:(NSObject *)objectID error:(NSError **)error;
- (NSObject *)fetchReminderWithObjectID:(NSObject *)objectID error:(NSError **)error;
- (NSObject *)fetchReminderWithDACalendarItemUniqueIdentifier:(NSString *)identifier inList:(NSObject *)list error:(NSError **)error;
- (NSArray *)fetchListSectionsInList:(NSObject *)list error:(NSError **)error;
- (NSObject *)fetchListSectionWithReminderID:(NSObject *)reminderID error:(NSError **)error;
- (NSObject *)updateList:(NSObject *)list;
- (NSObject *)sectionsContextChangeItem;
- (NSObject *)addListSectionWithDisplayName:(NSString *)name toListSectionContextChangeItem:(NSObject *)item;
- (void)setUnsavedMembershipsOfRemindersInSections:(NSObject *)memberships;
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

static void dumpSelectors(NSObject *obj, NSString *needle) {
    for (Class c = [obj class]; c && c != [NSObject class]; c = class_getSuperclass(c)) {
        unsigned n = 0; Method *m = class_copyMethodList(c, &n);
        for (unsigned i = 0; i < n; i++) {
            NSString *s = NSStringFromSelector(method_getName(m[i]));
            if ([s localizedCaseInsensitiveContainsString:needle]) printf("    %s %s\n", class_getName(c), s.UTF8String);
        }
        free(m);
    }
}

static NSObject *findSection(NSObject *view, NSObject *list, NSString *name) {
    NSError *err = nil;
    NSArray *sections = [view fetchListSectionsInList:list error:&err];
    if (!sections) die(@"fetch sections", err);
    for (NSObject *s in sections) if ([[s displayName] isEqualToString:name]) return s;
    return nil;
}

int main(void) { @autoreleasepool {
    NSString *listName = @"ledgerdemain-spike", *sectionName = @"octo/app";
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
    EKReminder *rem = [EKReminder reminderWithEventStore:ek];
    rem.title = [NSString stringWithFormat:@"rkspike %@", [NSDate date]];
    rem.calendar = cal;
    rem.URL = [NSURL URLWithString:@"https://example.com/rkspike"];
    if (![ek saveReminder:rem commit:YES error:&err]) die(@"save reminder", err);
    printf("EventKit: list %s, reminder %s\n", cal.calendarIdentifier.UTF8String, rem.calendarItemIdentifier.UTF8String);

    if (!dlopen("/System/Library/PrivateFrameworks/ReminderKit.framework/ReminderKit", RTLD_NOW)) die(@"dlopen ReminderKit", nil);
    NSObject *store = [RK(@"REMStore") initUserInteractive:YES];
    if (!store) die(@"REMStore init", nil);

    NSUUID *listUUID = [[NSUUID alloc] initWithUUIDString:cal.calendarIdentifier];
    NSObject *list = listUUID ? [store fetchListWithObjectID:[NSClassFromString(@"REMList") objectIDWithUUID:listUUID] error:&err] : nil;
    if (!list) die(@"map calendarIdentifier -> REMList", err);
    printf("ID mapping: calendarIdentifier -> REMList OK\n");

    NSUUID *remUUID = [[NSUUID alloc] initWithUUIDString:rem.calendarItemIdentifier];
    NSObject *rkRem = remUUID ? [store fetchReminderWithObjectID:[NSClassFromString(@"REMReminder") objectIDWithUUID:remUUID] error:&err] : nil;
    if (rkRem) printf("ID mapping: calendarItemIdentifier -> REMReminder OK\n");
    else {
        rkRem = [store fetchReminderWithDACalendarItemUniqueIdentifier:rem.calendarItemExternalIdentifier inList:list error:&err];
        if (!rkRem) die(@"map EKReminder -> REMReminder (tried both identifiers)", err);
        printf("ID mapping: only calendarItemExternalIdentifier -> REMReminder works\n");
    }

    NSObject *view = [RK(@"REMListSectionsDataView") initWithStore:store];
    NSObject *section = findSection(view, list, sectionName);
    if (section) printf("Section: reused\n");
    else {
        NSObject *req = [RK(@"REMSaveRequest") initWithStore:store];
        NSObject *ctx = [[req updateList:list] sectionsContextChangeItem];
        if (!ctx) die(@"list has no sections context (is the list in iCloud?)", nil);
        [req addListSectionWithDisplayName:sectionName toListSectionContextChangeItem:ctx];
        if (![req saveSynchronouslyWithError:&err]) die(@"create section", err);
        list = [store fetchListWithObjectID:[list remObjectID] error:&err];
        if (!list) die(@"re-fetch list", err);
        section = findSection(view, list, sectionName);
        if (!section) die(@"section saved but not found on read-back", nil);
        printf("Section: created\n");
    }

    NSUUID *member = [[rkRem remObjectID] uuid], *group = [objIDOf(section) uuid];
    if (!member || !group) die(@"could not get reminder/section UUIDs", nil);
    NSObject *req = [RK(@"REMSaveRequest") initWithStore:store];
    NSObject *ctx = [[req updateList:list] sectionsContextChangeItem];
    if (![ctx respondsToSelector:@selector(setUnsavedMembershipsOfRemindersInSections:)]) {
        printf("FAIL: %s lacks setUnsavedMembershipsOfRemindersInSections:. Candidates:\n", class_getName([ctx class]));
        dumpSelectors(ctx, @"ember");
        return 1;
    }
    NSObject *m = [RK(@"REMMembership") initWithMemberIdentifier:member groupIdentifier:group isObsolete:NO modifiedOn:[NSDate date]];
    [ctx setUnsavedMembershipsOfRemindersInSections:[RK(@"REMMemberships") initWithMemberships:@[m]]];
    if (![req saveSynchronouslyWithError:&err]) die(@"assign reminder to section", err);

    NSObject *now = nil;
    for (int i = 0; i < 5 && !now; i++) {
        now = [view fetchListSectionWithReminderID:[rkRem remObjectID] error:&err];
        if (!now) [NSThread sleepForTimeInterval:0.3];
    }
    if (!now) die(@"saved without error, but reminder reads back as in no section", err);
    printf("PASS: reminder reads back in section \"%s\"\n", [now displayName].UTF8String);
    return 0;
} }
