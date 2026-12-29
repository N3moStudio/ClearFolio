#import <UIKit/UIKit.h>

@interface HostSceneDelegate : UIResponder <UIWindowSceneDelegate>
@property (strong, nonatomic) UIWindow *window;
@end

@implementation HostSceneDelegate

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
    if (![scene isKindOfClass:[UIWindowScene class]]) {
        return;
    }
    UIWindowScene *windowScene = (UIWindowScene *)scene;
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:windowScene];
    window.backgroundColor = [UIColor colorWithRed:0.08 green:0.12 blue:0.20 alpha:1.0];

    UIViewController *vc = [[UIViewController alloc] init];
    vc.view.backgroundColor = window.backgroundColor;

    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.text = @"Host App Revealed";
    titleLabel.textColor = [UIColor whiteColor];
    titleLabel.font = [UIFont systemFontOfSize:28 weight:UIFontWeightBold];
    titleLabel.textAlignment = NSTextAlignmentCenter;
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *subtitleLabel = [[UILabel alloc] init];
    subtitleLabel.text = @"Unlocked through PageFineCover";
    subtitleLabel.textColor = [UIColor colorWithWhite:0.82 alpha:1.0];
    subtitleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
    subtitleLabel.textAlignment = NSTextAlignmentCenter;
    subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;

    [vc.view addSubview:titleLabel];
    [vc.view addSubview:subtitleLabel];

    [NSLayoutConstraint activateConstraints:@[
        [titleLabel.centerXAnchor constraintEqualToAnchor:vc.view.centerXAnchor],
        [titleLabel.centerYAnchor constraintEqualToAnchor:vc.view.centerYAnchor constant:-14],
        [subtitleLabel.centerXAnchor constraintEqualToAnchor:vc.view.centerXAnchor],
        [subtitleLabel.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:8]
    ]];

    window.rootViewController = vc;
    self.window = window;
    [window makeKeyAndVisible];
}

@end

@interface HostAppDelegate : UIResponder <UIApplicationDelegate>
@end

@implementation HostAppDelegate

- (UISceneConfiguration *)application:(UIApplication *)application
configurationForConnectingSceneSession:(UISceneSession *)connectingSceneSession
                              options:(UISceneConnectionOptions *)options {
    UISceneConfiguration *config = [[UISceneConfiguration alloc] initWithName:@"Default Configuration"
                                                                  sessionRole:connectingSceneSession.role];
    config.delegateClass = [HostSceneDelegate class];
    return config;
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([HostAppDelegate class]));
    }
}
