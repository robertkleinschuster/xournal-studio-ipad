#import "XSSyncSetupViewController.h"

#import "XSGitBridge.h"
#import "XSLibrary.h"
#import "XSSyncCenter.h"

static NSString *const kNameKey = @"gitName", *const kEmailKey = @"gitEmail";

@interface XSSyncSetupViewController () <UITextFieldDelegate>
@end

@implementation XSSyncSetupViewController {
    XSSyncSetupMode _mode;
    NSURL *_folder;
    void (^_done)(NSURL *);
    UITextField *_url, *_user, *_token, *_name, *_email;
    UILabel *_error;
    UIActivityIndicatorView *_spinner;
    UIBarButtonItem *_go;
}

+ (UIViewController *)sheetWithMode:(XSSyncSetupMode)mode folder:(NSURL *)folder done:(void (^)(NSURL *))done {
    XSSyncSetupViewController *form = [XSSyncSetupViewController new];
    form->_mode = mode;
    form->_folder = folder;
    form->_done = [done copy];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:form];
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    return nav;
}

- (UITextField *)field:(NSString *)placeholder secure:(BOOL)secure keyboard:(UIKeyboardType)keyboard {
    UITextField *f = [UITextField new];
    f.placeholder = placeholder;
    f.borderStyle = UITextBorderStyleRoundedRect;
    f.secureTextEntry = secure;
    f.keyboardType = keyboard;
    f.autocapitalizationType = UITextAutocapitalizationTypeNone;
    f.autocorrectionType = UITextAutocorrectionTypeNo;
    f.returnKeyType = UIReturnKeyNext;
    f.delegate = self;
    f.accessibilityLabel = placeholder;
    [f addTarget:self action:@selector(changed) forControlEvents:UIControlEventEditingChanged];
    return f;
}

- (UILabel *)label:(NSString *)text style:(UIFontTextStyle)style {
    UILabel *l = [UILabel new];
    l.text = text;
    l.font = [UIFont preferredFontForTextStyle:style];
    l.numberOfLines = 0;
    if (style != UIFontTextStyleHeadline) l.textColor = UIColor.secondaryLabelColor;
    return l;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    BOOL clone = _mode == XSSyncSetupClone;
    self.title = clone ? @"Aus Git klonen" : @"Mit Git verbinden";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
                                                                                          target:self action:@selector(cancel)];
    _go = [[UIBarButtonItem alloc] initWithTitle:clone ? @"Klonen" : @"Verbinden" style:UIBarButtonItemStyleProminent
                                          target:self action:@selector(go)];
    self.navigationItem.rightBarButtonItem = _go;

    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    _url = [self field:@"https://github.com/name/notizen.git" secure:NO keyboard:UIKeyboardTypeURL];
    _user = [self field:@"Benutzername" secure:NO keyboard:UIKeyboardTypeDefault];
    _token = [self field:@"Token (Personal Access Token)" secure:YES keyboard:UIKeyboardTypeDefault];
    _name = [self field:@"Name" secure:NO keyboard:UIKeyboardTypeDefault];
    _name.autocapitalizationType = UITextAutocapitalizationTypeWords;
    _name.text = [defaults stringForKey:kNameKey];
    _email = [self field:@"E-Mail" secure:NO keyboard:UIKeyboardTypeEmailAddress];
    _email.text = [defaults stringForKey:kEmailKey];
    _email.returnKeyType = UIReturnKeyGo;
    _error = [self label:nil style:UIFontTextStyleFootnote];
    _error.textColor = UIColor.systemRedColor;
    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _spinner.hidesWhenStopped = YES;

    NSString *intro = clone
        ? [NSString stringWithFormat:@"Holt ein Git-Repository mit Notizen in einen neuen Ordner in „%@“. Danach wird es "
           "automatisch synchronisiert – mit der Windows-App und anderen Geräten.", [self folderName]]
        : [NSString stringWithFormat:@"Lädt die Notizen in „%@“ in ein leeres Git-Repository hoch und hält sie danach "
           "synchronisiert. Ein Repository, das schon Notizen hat, wird stattdessen geklont.", [self folderName]];
    NSArray *rows = @[
        [self label:intro style:UIFontTextStyleSubheadline],
        [self label:@"Server" style:UIFontTextStyleHeadline], _url,
        [self label:@"Anmeldung" style:UIFontTextStyleHeadline], _user, _token,
        [self label:@"Für GitHub: ein Fine-grained Personal Access Token mit Zugriff auf dieses Repository und dem Recht "
                     "„Contents: Read and write“. Er bleibt nur auf diesem Gerät (Schlüsselbund)." style:UIFontTextStyleFootnote],
        [self label:@"Commits von" style:UIFontTextStyleHeadline], _name, _email,
        _spinner, _error,
    ];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:rows];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 10;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    [scroll addSubview:stack];
    [self.view addSubview:scroll];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor], [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor], [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:20],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-20],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.trailingAnchor constant:-20],
    ]];
    [self changed];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [_url becomeFirstResponder];
}

- (NSString *)folderName {
    return [_folder.URLByStandardizingPath isEqual:XSLibrary.shared.root] ? @"Bibliothek" : _folder.lastPathComponent;
}

- (NSString *)trimmed:(UITextField *)f {
    return [f.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
}

- (void)changed {
    _go.enabled = !_spinner.isAnimating && [self trimmed:_url].length && [self trimmed:_name].length && [self trimmed:_email].length;
}

- (BOOL)textFieldShouldReturn:(UITextField *)f {
    NSArray *order = @[_url, _user, _token, _name, _email];
    NSUInteger i = [order indexOfObject:f];
    if (i + 1 < order.count) [order[i + 1] becomeFirstResponder];
    else if (_go.enabled) [self go];
    return NO;
}

- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }

// The new folder for a clone: named after the repository ("notizen.git" -> "notizen"), free in the folder shown.
- (NSURL *)cloneTarget:(NSString *)url {
    NSString *name = [[url stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]] lastPathComponent];
    if ([name.pathExtension.lowercaseString isEqualToString:@"git"]) name = name.stringByDeletingPathExtension;
    if (!name.length || [name containsString:@":"]) name = @"Notizen";
    return [XSLibrary.shared freeURLIn:_folder name:name extension:@""];
}

- (void)go {
    [self.view endEditing:YES];
    NSString *url = [self trimmed:_url], *name = [self trimmed:_name], *email = [self trimmed:_email];
    [NSUserDefaults.standardUserDefaults setObject:name forKey:kNameKey];
    [NSUserDefaults.standardUserDefaults setObject:email forKey:kEmailKey];
    NSURL *target = _folder;
    if (_mode == XSSyncSetupClone) {
        target = [self cloneTarget:url];
        NSError *error = nil;
        if (![NSFileManager.defaultManager createDirectoryAtURL:target withIntermediateDirectories:NO attributes:nil error:&error]) {
            _error.text = error.localizedDescription;
            return;
        }
    }
    _error.text = nil;
    [_spinner startAnimating];
    [self changed];
    BOOL clone = _mode == XSSyncSetupClone;
    __weak XSSyncSetupViewController *weakSelf = self;
    [XSSyncCenter.shared connect:target url:url user:[self trimmed:_user] token:_token.text ?: @"" name:name email:email
                      completion:^(NSError *error) {
        XSSyncSetupViewController *s = weakSelf;
        if (error && clone) [NSFileManager.defaultManager removeItemAtURL:target error:nil];   // empty again: it never was
        if (!s) return;
        [s->_spinner stopAnimating];
        [s changed];
        if (error) { s->_error.text = error.localizedDescription; return; }
        void (^done)(NSURL *) = s->_done;
        [s dismissViewControllerAnimated:YES completion:^{ done(target); }];
    }];
}

@end
