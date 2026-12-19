// Reminders sections through Apple's private ReminderKit framework. EventKit
// has no section API, so this is the only way to put a reminder in one
// without writing to the Reminders database. ReminderKit is loaded with
// dlopen, never linked, and every class and selector is checked first
// (LDRSections.isAvailable), so a macOS that changes it costs sections only.
// scripts/rkspike.m tries the same calls on their own.
#if __APPLE__
#import "ReminderKitBridge.h"
#import <dlfcn.h>

// Signatures for the private selectors. Declarations only; nothing links ReminderKit.
@interface NSObject (LDRReminderKit)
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
- (NSArray *)fetchListSectionsInList:(NSObject *)list error:(NSError **)error;
- (NSObject *)fetchListSectionWithReminderID:(NSObject *)reminderID error:(NSError **)error;
- (NSObject *)updateList:(NSObject *)list;
- (NSObject *)sectionsContextChangeItem;
- (NSObject *)addListSectionWithDisplayName:(NSString *)name toListSectionContextChangeItem:(NSObject *)item;
- (void)setUnsavedMembershipsOfRemindersInSections:(NSObject *)memberships;
- (void)setUnsavedSectionIDsOrdering:(NSArray *)ordering;
- (void)setShouldUpdateSectionsOrdering:(BOOL)update;
- (BOOL)saveSynchronouslyWithError:(NSError **)error;
@end

static Class LDRClass(NSString *name) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dlopen("/System/Library/PrivateFrameworks/ReminderKit.framework/ReminderKit", RTLD_NOW);
    });
    return NSClassFromString(name);
}

#define RK(name) ((NSObject *)[LDRClass(name) alloc])

static NSError *LDRError(NSString *message, NSError *underlying) {
    NSMutableDictionary *info = [@{NSLocalizedDescriptionKey: message} mutableCopy];
    if (underlying) info[NSUnderlyingErrorKey] = underlying;
    return [NSError errorWithDomain:@"ledgerdemain.sections" code:1 userInfo:info];
}

static NSObject *LDRObjectID(NSString *className, NSString *identifier) {
    NSUUID *uuid = [[NSUUID alloc] initWithUUIDString:identifier];
    return uuid ? [LDRClass(className) objectIDWithUUID:uuid] : nil;
}

static NSObject *LDRObjectIDOf(NSObject *object) {
    if ([object respondsToSelector:@selector(remObjectID)]) return [object remObjectID];
    return [object objectID];
}

static NSObject *LDRSectionNamed(NSArray *sections, NSString *name) {
    for (NSObject *section in sections)
        if ([[section displayName] isEqualToString:name]) return section;
    return nil;
}

static NSError *LDRAssign(NSString *reminderIdentifier, NSString *name, NSString *listIdentifier) {
    if (!LDRSections.isAvailable) return LDRError(@"ReminderKit sections are unavailable on this macOS", nil);
    NSObject *listID = LDRObjectID(@"REMList", listIdentifier);
    NSObject *reminderID = LDRObjectID(@"REMReminder", reminderIdentifier);
    if (!listID || !reminderID) return LDRError(@"identifier is not a UUID", nil);

    NSError *err = nil;
    NSObject *store = [RK(@"REMStore") initUserInteractive:YES];
    NSObject *view = [RK(@"REMListSectionsDataView") initWithStore:store];
    NSObject *list = [store fetchListWithObjectID:listID error:&err];
    if (!list) return LDRError(@"list not found", err);
    NSObject *reminder = [store fetchReminderWithObjectID:reminderID error:&err];
    if (!reminder) return LDRError(@"reminder not found", err);

    // Find the section, or create it in a save of its own.
    NSArray *sections = [view fetchListSectionsInList:list error:&err];
    if (!sections) return LDRError(@"could not read sections", err);
    NSObject *section = LDRSectionNamed(sections, name);
    if (!section) {
        NSObject *request = [RK(@"REMSaveRequest") initWithStore:store];
        NSObject *context = [[request updateList:list] sectionsContextChangeItem];
        if (!context) return LDRError(@"list does not support sections", nil);
        [request addListSectionWithDisplayName:name toListSectionContextChangeItem:context];
        if (![request saveSynchronouslyWithError:&err]) return LDRError(@"could not create section", err);
        list = [store fetchListWithObjectID:listID error:&err];
        if (!list) return LDRError(@"list not found after creating section", err);
        sections = [view fetchListSectionsInList:list error:&err];
        section = LDRSectionNamed(sections, name);
        if (!section) return LDRError(@"section was saved but cannot be read back", err);
    }

    // Stage one membership through updateList: and save.
    NSUUID *member = [[reminder remObjectID] uuid];
    NSUUID *group = [LDRObjectIDOf(section) uuid];
    if (!member || !group) return LDRError(@"could not read reminder or section UUID", nil);
    NSObject *request = [RK(@"REMSaveRequest") initWithStore:store];
    NSObject *context = [[request updateList:list] sectionsContextChangeItem];
    if (![context respondsToSelector:@selector(setUnsavedMembershipsOfRemindersInSections:)])
        return LDRError(@"cannot set section memberships on this macOS", nil);
    NSObject *membership = [RK(@"REMMembership") initWithMemberIdentifier:member
                                                          groupIdentifier:group
                                                               isObsolete:NO
                                                               modifiedOn:[NSDate date]];
    [context setUnsavedMembershipsOfRemindersInSections:[RK(@"REMMemberships") initWithMemberships:@[membership]]];
    if (![request saveSynchronouslyWithError:&err]) return LDRError(@"could not move reminder into section", err);
    return nil;
}

static NSString *LDRSectionName(NSString *reminderIdentifier, NSError **failure) {
    if (!LDRSections.isAvailable) { *failure = LDRError(@"ReminderKit sections are unavailable on this macOS", nil); return nil; }
    NSObject *reminderID = LDRObjectID(@"REMReminder", reminderIdentifier);
    if (!reminderID) { *failure = LDRError(@"identifier is not a UUID", nil); return nil; }

    NSError *err = nil;
    NSObject *store = [RK(@"REMStore") initUserInteractive:YES];
    NSObject *view = [RK(@"REMListSectionsDataView") initWithStore:store];
    NSObject *section = [view fetchListSectionWithReminderID:reminderID error:&err];
    if (section) return [section displayName] ?: @"";
    // -3009 is how ReminderKit reports "in no section".
    if (!err || ([err.domain isEqualToString:@"com.apple.reminderkit"] && err.code == -3009)) return @"";
    *failure = LDRError(@"could not read the reminder's section", err);
    return nil;
}

static NSArray<LDRSection *> *LDRListSections(NSString *listIdentifier, NSError **failure) {
    if (!LDRSections.isAvailable) { *failure = LDRError(@"ReminderKit sections are unavailable on this macOS", nil); return nil; }
    NSObject *listID = LDRObjectID(@"REMList", listIdentifier);
    if (!listID) { *failure = LDRError(@"identifier is not a UUID", nil); return nil; }
    NSError *err = nil;
    NSObject *store = [RK(@"REMStore") initUserInteractive:YES];
    NSObject *view = [RK(@"REMListSectionsDataView") initWithStore:store];
    NSObject *list = [store fetchListWithObjectID:listID error:&err];
    if (!list) { *failure = LDRError(@"list not found", err); return nil; }
    NSArray *sections = [view fetchListSectionsInList:list error:&err];
    if (!sections) { *failure = LDRError(@"could not read sections", err); return nil; }
    NSMutableArray<LDRSection *> *result = [NSMutableArray array];
    for (NSObject *section in sections) {
        NSString *uuid = [[LDRObjectIDOf(section) uuid] UUIDString];
        if (!uuid) { *failure = LDRError(@"could not read a section's UUID", nil); return nil; }
        [result addObject:[[LDRSection alloc] initWithIdentifier:uuid name:[section displayName] ?: @""]];
    }
    return result;
}

static NSError *LDROrder(NSString *listIdentifier, NSArray<NSString *> *identifiers) {
    if (!LDRSections.canOrderSections) return LDRError(@"ordering sections is unavailable on this macOS", nil);
    NSObject *listID = LDRObjectID(@"REMList", listIdentifier);
    if (!listID) return LDRError(@"identifier is not a UUID", nil);
    NSMutableArray *ordering = [NSMutableArray array];
    for (NSString *identifier in identifiers) {
        NSObject *sectionID = LDRObjectID(@"REMListSection", identifier);
        if (!sectionID) return LDRError(@"section identifier is not a UUID", nil);
        [ordering addObject:sectionID];
    }
    NSError *err = nil;
    NSObject *store = [RK(@"REMStore") initUserInteractive:YES];
    NSObject *list = [store fetchListWithObjectID:listID error:&err];
    if (!list) return LDRError(@"list not found", err);
    NSObject *request = [RK(@"REMSaveRequest") initWithStore:store];
    NSObject *context = [[request updateList:list] sectionsContextChangeItem];
    if (!context) return LDRError(@"list does not support sections", nil);
    [context setUnsavedSectionIDsOrdering:ordering];
    [context setShouldUpdateSectionsOrdering:YES];
    if (![request saveSynchronouslyWithError:&err]) return LDRError(@"could not save the order of the sections", err);
    return nil;
}

@implementation LDRSection

- (instancetype)initWithIdentifier:(NSString *)identifier name:(NSString *)name {
    if ((self = [super init])) {
        _identifier = [identifier copy];
        _name = [name copy];
    }
    return self;
}

@end

@implementation LDRSections

+ (BOOL)isAvailable {
    static BOOL available;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSDictionary<NSString *, NSArray<NSString *> *> *needed = @{
            @"REMStore": @[@"initUserInteractive:", @"fetchListWithObjectID:error:", @"fetchReminderWithObjectID:error:"],
            @"REMSaveRequest": @[@"initWithStore:", @"updateList:", @"addListSectionWithDisplayName:toListSectionContextChangeItem:", @"saveSynchronouslyWithError:"],
            @"REMListChangeItem": @[@"sectionsContextChangeItem"],
            @"REMListSectionsDataView": @[@"initWithStore:", @"fetchListSectionsInList:error:", @"fetchListSectionWithReminderID:error:"],
            @"REMMembership": @[@"initWithMemberIdentifier:groupIdentifier:isObsolete:modifiedOn:"],
            @"REMMemberships": @[@"initWithMemberships:"],
            @"REMList": @[@"remObjectID"],
            @"REMReminder": @[@"remObjectID"],
        };
        BOOL ok = YES;
        for (NSString *name in needed) {
            Class cls = LDRClass(name);
            if (!cls) { ok = NO; continue; }
            for (NSString *selector in needed[name])
                if (![cls instancesRespondToSelector:NSSelectorFromString(selector)]) ok = NO;
        }
        available = ok
            && [LDRClass(@"REMList") respondsToSelector:@selector(objectIDWithUUID:)]
            && [LDRClass(@"REMReminder") respondsToSelector:@selector(objectIDWithUUID:)];
    });
    return available;
}

+ (BOOL)assignReminder:(NSString *)reminderIdentifier toSection:(NSString *)name inList:(NSString *)listIdentifier error:(NSError **)error {
    NSError *failure = nil;
    @try {
        failure = LDRAssign(reminderIdentifier, name, listIdentifier);
    } @catch (NSException *exception) {
        failure = LDRError([NSString stringWithFormat:@"ReminderKit raised %@: %@", exception.name, exception.reason], nil);
    }
    if (failure && error) *error = failure;
    return failure == nil;
}

+ (BOOL)canOrderSections {
    if (!LDRSections.isAvailable) return NO;
    Class context = LDRClass(@"REMListSectionContextChangeItem");
    return context
        && [context instancesRespondToSelector:@selector(setUnsavedSectionIDsOrdering:)]
        && [context instancesRespondToSelector:@selector(setShouldUpdateSectionsOrdering:)]
        && [LDRClass(@"REMListSection") respondsToSelector:@selector(objectIDWithUUID:)];
}

+ (nullable NSArray<LDRSection *> *)sectionsInList:(NSString *)listIdentifier error:(NSError **)error {
    NSError *failure = nil;
    NSArray<LDRSection *> *sections = nil;
    @try {
        sections = LDRListSections(listIdentifier, &failure);
    } @catch (NSException *exception) {
        failure = LDRError([NSString stringWithFormat:@"ReminderKit raised %@: %@", exception.name, exception.reason], nil);
    }
    if (!sections && error) *error = failure;
    return sections;
}

+ (BOOL)orderSectionsInList:(NSString *)listIdentifier identifiers:(NSArray<NSString *> *)identifiers error:(NSError **)error {
    NSError *failure = nil;
    @try {
        failure = LDROrder(listIdentifier, identifiers);
    } @catch (NSException *exception) {
        failure = LDRError([NSString stringWithFormat:@"ReminderKit raised %@: %@", exception.name, exception.reason], nil);
    }
    if (failure && error) *error = failure;
    return failure == nil;
}

+ (nullable NSString *)sectionNameForReminder:(NSString *)reminderIdentifier error:(NSError **)error {
    NSError *failure = nil;
    NSString *name = nil;
    @try {
        name = LDRSectionName(reminderIdentifier, &failure);
    } @catch (NSException *exception) {
        failure = LDRError([NSString stringWithFormat:@"ReminderKit raised %@: %@", exception.name, exception.reason], nil);
    }
    if (!name && error) *error = failure;
    return name;
}

@end
#endif
