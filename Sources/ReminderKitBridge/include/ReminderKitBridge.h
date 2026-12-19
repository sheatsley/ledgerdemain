#if __APPLE__
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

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
@end

NS_ASSUME_NONNULL_END
#endif
