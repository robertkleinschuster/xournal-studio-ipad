#import "XSFeedbackSheet.h"
#import "XSPortalFeedback.h"
#import <sys/sysctl.h>

@implementation XSFeedbackSheet {
    UIImage *_snapshot;
    UISwitch *_include;
    UITextView *_comment;
    UILabel *_placeholder;
    UIStackView *_form;
    UIActivityIndicatorView *_spinner;
    BOOL _sending;
}

- (instancetype)initWithSnapshot:(UIImage *)snapshot {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _snapshot = snapshot;
        self.preferredContentSize = CGSizeMake(480, 520);
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Feedback";
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Abbrechen"
        style:UIBarButtonItemStylePlain target:self action:@selector(cancel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Senden"
        style:UIBarButtonItemStylePlain target:self action:@selector(send)];
    UIImageView *preview = [[UIImageView alloc] initWithImage:_snapshot];
    preview.contentMode = UIViewContentModeScaleAspectFit;
    [preview.heightAnchor constraintEqualToConstant:140].active = YES;
    UILabel *label = [UILabel new];
    label.text = @"Bildschirmfoto mitsenden";
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    label.numberOfLines = 0;
    _include = [UISwitch new];
    _include.on = YES;
    [_include addTarget:self action:@selector(changed) forControlEvents:UIControlEventValueChanged];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[label, _include]];
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 12;
    _comment = [UITextView new];
    _comment.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _comment.backgroundColor = UIColor.secondarySystemBackgroundColor;
    _comment.layer.cornerRadius = 8;
    _placeholder = [UILabel new];
    _placeholder.text = @"Was ist dir aufgefallen?";
    _placeholder.font = _comment.font;
    _placeholder.textColor = UIColor.placeholderTextColor;
    _placeholder.translatesAutoresizingMaskIntoConstraints = NO;
    [_comment addSubview:_placeholder];
    [NSLayoutConstraint activateConstraints:@[
        [_placeholder.leadingAnchor constraintEqualToAnchor:_comment.frameLayoutGuide.leadingAnchor constant:5],
        [_placeholder.topAnchor constraintEqualToAnchor:_comment.frameLayoutGuide.topAnchor constant:8],
        [_placeholder.trailingAnchor constraintLessThanOrEqualToAnchor:_comment.frameLayoutGuide.trailingAnchor constant:-5],
    ]];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changed)
        name:UITextViewTextDidChangeNotification object:_comment];
    _form = [[UIStackView alloc] initWithArrangedSubviews:@[preview, row, _comment]];
    _form.axis = UILayoutConstraintAxisVertical;
    _form.spacing = 16;
    _form.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_form];
    [NSLayoutConstraint activateConstraints:@[
        [_form.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:16],
        [_form.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:20],
        [_form.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-20],
        [_form.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:-16],
    ]];
    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    [self changed];
}

- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }

- (NSString *)comment {
    return [_comment.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

- (void)changed {
    _placeholder.hidden = _comment.text.length > 0;
    self.navigationItem.rightBarButtonItem.enabled = !_sending && (self.comment.length > 0 || _include.on);
}

- (void)setSending:(BOOL)sending {
    _sending = sending;
    self.navigationController.modalInPresentation = sending;
    _form.userInteractionEnabled = !sending;
    _form.alpha = sending ? 0.5 : 1;
    self.navigationItem.leftBarButtonItem.enabled = !sending;
    if (sending) {
        [_spinner startAnimating];
        self.navigationItem.titleView = _spinner;
    } else {
        [_spinner stopAnimating];
        self.navigationItem.titleView = nil;
    }
    [self changed];
}

- (void)send {
    if (_sending || (!self.comment.length && !_include.on)) return;
    [self.view endEditing:YES];
    [self setSending:YES];
    NSDictionary *info = NSBundle.mainBundle.infoDictionary;
    size_t size = 0;
    sysctlbyname("hw.machine", NULL, &size, NULL, 0);
    NSMutableData *machine = [NSMutableData dataWithLength:size];
    NSString *model = @"";
    if (size && sysctlbyname("hw.machine", machine.mutableBytes, &size, NULL, 0) == 0)
        model = [NSString stringWithUTF8String:machine.bytes] ?: @"";
    NSMutableDictionary *body = [@{@"comment": self.comment, @"build": info[@"CFBundleVersion"] ?: @"",
        @"model": model, @"os": [@"iOS " stringByAppendingString:UIDevice.currentDevice.systemVersion]} mutableCopy];
    if (_include.on) {
        CGFloat width = _snapshot.size.width * _snapshot.scale, height = _snapshot.size.height * _snapshot.scale;
        CGFloat ratio = MIN(1, 2048 / MAX(width, height));
        CGSize dimensions = CGSizeMake(floor(width * ratio), floor(height * ratio));
        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
        format.scale = 1;
        format.opaque = YES;
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:dimensions format:format];
        UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [self->_snapshot drawInRect:(CGRect){CGPointZero, dimensions}];
        }];
        body[@"screenshot"] = [UIImageJPEGRepresentation(image, 0.7) base64EncodedStringWithOptions:0];
    }
    NSString *portal = info[@"DevPortalURL"];
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@api/apps/%@/feedback", portal, NSBundle.mainBundle.bundleIdentifier]];
    if (!url) { [self finished:NO message:nil]; return; }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = @"POST";
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    NSString *token = XSPortalToken();
    if (token) [request setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
    request.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    NSURLSessionConfiguration *config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    config.timeoutIntervalForRequest = 120;
    config.timeoutIntervalForResource = 120;
    config.waitsForConnectivity = NO;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:config];
    [[session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        [session finishTasksAndInvalidate];
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSDictionary *answer = [json isKindOfClass:NSDictionary.class] ? json : @{};
        BOOL success = !error && status == 200 && [answer[@"state"] isEqual:@"received"];
        NSString *message = nil;
        if (!error && (status == 400 || status == 401 || status == 404 || status == 403) &&
            [answer[@"message"] isKindOfClass:NSString.class]) message = answer[@"message"];
        dispatch_async(dispatch_get_main_queue(), ^{ [self finished:success message:message]; });
    }] resume];
}

- (void)finished:(BOOL)success message:(NSString *)message {
    [self setSending:NO];
    if (success) {
        UIViewController *presenter = self.navigationController.presentingViewController;
        [self dismissViewControllerAnimated:YES completion:^{
            UIAlertController *thanks = [UIAlertController alertControllerWithTitle:@"Danke! Dein Feedback ist angekommen."
                message:nil preferredStyle:UIAlertControllerStyleAlert];
            [thanks addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
            [presenter presentViewController:thanks animated:YES completion:nil];
        }];
    } else {
        UIAlertController *failure = [UIAlertController alertControllerWithTitle:@"Feedback"
            message:message.length ? message : @"Feedback konnte nicht gesendet werden." preferredStyle:UIAlertControllerStyleAlert];
        [failure addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:nil]];
        [failure addAction:[UIAlertAction actionWithTitle:@"Erneut versuchen" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [self send];
        }]];
        [self presentViewController:failure animated:YES completion:nil];
    }
}

@end
