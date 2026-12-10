#import "XSFolderPicker.h"

#import "XSLibrary.h"

@implementation XSFolderPicker {
    NSArray<NSURL *> *_folders;
    NSIndexPath *_selected;
    NSString *_action;
    void (^_chosen)(NSURL *);
}

+ (UIViewController *)sheetWithTitle:(NSString *)title action:(NSString *)action chosen:(void (^)(NSURL *))chosen {
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:
        [[XSFolderPicker alloc] initWithTitle:title action:action chosen:chosen]];
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    return nav;
}

- (instancetype)initWithTitle:(NSString *)title action:(NSString *)action chosen:(void (^)(NSURL *))chosen {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        self.title = title;
        _action = action;
        _chosen = [chosen copy];
        _folders = [XSLibrary.shared allFolders];
        _selected = [NSIndexPath indexPathForRow:0 inSection:0];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
                                                                                          target:self action:@selector(cancel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:_action style:UIBarButtonItemStyleProminent
                                                                             target:self action:@selector(done)];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return (NSInteger)_folders.count; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"f"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"f"];
    NSURL *f = _folders[(NSUInteger)indexPath.row];
    NSURL *top = [XSLibrary.shared rootOf:f] ?: XSLibrary.shared.root;
    BOOL library = [top.path isEqualToString:XSLibrary.shared.root.path];
    NSString *root = top.URLByStandardizingPath.path, *path = f.URLByStandardizingPath.path;
    NSString *rel = [path isEqualToString:root] || path.length <= root.length ? @"" : [path substringFromIndex:root.length + 1];
    NSUInteger depth = rel.length ? rel.pathComponents.count : 0;
    UIListContentConfiguration *c = cell.defaultContentConfiguration;
    c.text = depth ? f.lastPathComponent : library ? @"Bibliothek" : top.lastPathComponent;
    c.image = [UIImage systemImageNamed:depth ? @"folder" : library ? @"books.vertical" : @"externaldrive"];
    c.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 16 + 20 * (CGFloat)depth, 0, 0);
    cell.contentConfiguration = c;
    cell.accessoryType = [indexPath isEqual:_selected] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    NSIndexPath *old = _selected;
    _selected = indexPath;
    [tableView reloadRowsAtIndexPaths:@[old, indexPath] withRowAnimation:UITableViewRowAnimationNone];
}

- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)done {
    NSURL *folder = _folders[(NSUInteger)_selected.row];
    void (^chosen)(NSURL *) = _chosen;
    [self dismissViewControllerAnimated:YES completion:^{ chosen(folder); }];
}

@end
