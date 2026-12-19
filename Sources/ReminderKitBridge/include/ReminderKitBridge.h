#if __APPLE__
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// A section of a list: its identifier (a UUID) and its name.
@interface LDRSection : NSObject
@property (readonly, copy) NSString *identifier;
@property (readonly, copy) NSString *name;
- (instancetype)initWithIdentifier:(NSString *)identifier name:(NSString *)name;
@end

/// Reminders sections through Apple's private ReminderKit framework, loaded at run time.
/// Identifiers are EventKit's: EKCalendar.calendarIdentifier and EKReminder.calendarItemIdentifier.
/// Every call blocks on the Reminders daemon, so keep them off the main thread.
@interface LDRSections : NSObject

/// NO when ReminderKit, or a class or selector this file relies on, is missing on this macOS.
@property (class, readonly) BOOL isAvailable;

/// Puts the reminder in the section called `name` in its list, creating the section if needed.
+ (BOOL)assignReminder:(NSString *)reminderIdentifier
             toSection:(NSString *)name
                inList:(NSString *)listIdentifier
                 error:(NSError **)error;

/// The name of the section the reminder is in, or "" when it is in none.
+ (nullable NSString *)sectionNameForReminder:(NSString *)reminderIdentifier
                                        error:(NSError **)error;

/// NO when this macOS lacks what ordering sections needs, which leaves the
/// rest of sections working.
@property (class, readonly) BOOL canOrderSections;

/// The list's sections, in the order Reminders shows them.
+ (nullable NSArray<LDRSection *> *)sectionsInList:(NSString *)listIdentifier
                                             error:(NSError **)error
    NS_SWIFT_NAME(sections(inList:));

/// Saves the order of the list's sections, by their identifiers.
+ (BOOL)orderSectionsInList:(NSString *)listIdentifier
                identifiers:(NSArray<NSString *> *)identifiers
                      error:(NSError **)error
    NS_SWIFT_NAME(orderSections(inList:identifiers:));
@end

NS_ASSUME_NONNULL_END
#endif
