#import "XSColorPaletteSheet.h"
#import "XSColorPalettes.h"
#import "XSToolSettings.h"

@interface XSColorPaletteSheet () <UIColorPickerViewControllerDelegate, UIAdaptivePresentationControllerDelegate>
@end

@implementation XSColorPaletteSheet {
    XSToolSettings *_settings;
    void (^_changed)(void);
    NSString *_editingID;
    NSInteger _colorIndex;
    BOOL _pickerApplied;
}
- (instancetype)initWithSettings:(XSToolSettings *)settings changed:(void (^)(void))changed {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) { _settings = settings; _changed = [changed copy]; }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.allowsSelectionDuringEditing = YES;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(libraryChanged:)
        name:@"XSColorPalettesChanged" object:XSColorPalettes.shared];
    self.title = _editingID ? [self edited].name : @"Farbpaletten";
    if (!_editingID) self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Fertig"
        style:UIBarButtonItemStyleProminent target:self action:@selector(done)];
    else self.editing = YES;   // colors can be reordered and removed
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)libraryChanged:(NSNotification *)notification {
    if (_editingID && ![self edited]) {
        if (self.navigationController.topViewController == self) [self.navigationController popViewControllerAnimated:YES];
        return;
    }
    if (_editingID) self.title = [self edited].name;
    [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self libraryChanged:nil]; }
- (void)done { [self dismissViewControllerAnimated:YES completion:nil]; }
- (XSColorPalette *)edited { return [XSColorPalettes.shared paletteWithID:_editingID]; }
- (BOOL)hasDocumentPalette {
    XSColorPalette *p = _settings.colorPalette;
    XSColorPalette *local = [XSColorPalettes.shared paletteWithID:p.identifier];
    return p && (!local || ![local.name isEqualToString:p.name] || ![local.rgb isEqualToArray:p.rgb]);
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return _editingID ? 2 : 3; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (_editingID) return section == 0 ? 5 : (NSInteger)[self edited].rgb.count + 2;
    if (section == 0) return (NSInteger)XSColorPalettes.shared.palettes.count + 1;
    if (section == 1) return [self hasDocumentPalette] ? 1 : 0;
    return 3;
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (_editingID) return section == 0 ? @"Palette" : @"Farben (zum Sortieren ziehen)";
    return @[@"Aktive Farbpalette", @"Im Dokument", @"Paletten verwalten"][(NSUInteger)section];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (_editingID && section == 0) return @"Die Bibliothek der Paletten gilt für die ganze Installation. Die aktive Palette wird auch im Dokument gespeichert.";
    if (!_editingID && section == 0) return @"Tippen wählt die Palette. Mit ⓘ bearbeiten Sie Farben, Name und die Standardpalette für neue Dokumente.";
    if (!_editingID && section == 1 && [self hasDocumentPalette]) return @"Diese Palette bleibt im Dokument erhalten. Mit „Aktive Palette kopieren“ übernehmen Sie sie in Ihre Bibliothek.";
    return nil;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    if (_editingID) {
        XSColorPalette *p = [self edited];
        if (path.section == 0) {
            cell.textLabel.text = @[@"Umbenennen …", @"Duplizieren …", @"Standard für neue Dokumente", @"Palette löschen …", @"Werkzeugfarben als Standard"][(NSUInteger)path.row];
            if (path.row == 2 && [XSColorPalettes.shared.defaultID isEqualToString:p.identifier]) cell.accessoryType = UITableViewCellAccessoryCheckmark;
            if (path.row == 3) cell.textLabel.textColor = UIColor.systemRedColor;
        } else if (path.row < (NSInteger)p.rgb.count) {
            cell.textLabel.text = p.colorNames[(NSUInteger)path.row];
            cell.imageView.image = [[UIImage systemImageNamed:@"circle.fill"] imageWithTintColor:p.colors[(NSUInteger)path.row]
                renderingMode:UIImageRenderingModeAlwaysOriginal];
            cell.detailTextLabel.text = @"Tippen zum Bearbeiten";
        } else cell.textLabel.text = path.row == (NSInteger)p.rgb.count ? @"Farbe hinzufügen …" : @"Standardfarben ergänzen";
    } else if (path.section == 0 || path.section == 1) {
        XSColorPalette *p = path.section == 1 ? _settings.colorPalette : path.row == 0 ? nil : XSColorPalettes.shared.palettes[(NSUInteger)path.row - 1];
        cell.textLabel.text = p ? p.name : @"Werkzeugfarben";
        BOOL selected = p ? [_settings.colorPalette.identifier isEqualToString:p.identifier] &&
            [_settings.colorPalette.rgb isEqualToArray:p.rgb] && [_settings.colorPalette.name isEqualToString:p.name] : !_settings.colorPalette;
        NSString *defaultID = XSColorPalettes.shared.defaultID;
        BOOL isDefault = path.section == 0 && (p ? [defaultID isEqualToString:p.identifier] : !defaultID.length);
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@%@", selected ? @"Aktiv" : @"", isDefault ? (selected ? @" · Standard für neue Dokumente" : @"Standard für neue Dokumente") : @""];
        cell.accessoryType = path.section == 0 && path.row > 0 ? UITableViewCellAccessoryDetailButton : selected ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    } else cell.textLabel.text = @[@"Neue Palette …", @"Aktive Palette kopieren …", @"Werkzeugfarben als Standard für neue Dokumente"][(NSUInteger)path.row];
    return cell;
}
- (void)select:(XSColorPalette *)palette {
    _settings.colorPalette = palette;
    if (_changed) _changed();
    [self.tableView reloadData];
}
- (void)edit:(NSString *)identifier {
    XSColorPaletteSheet *sheet = [[XSColorPaletteSheet alloc] initWithSettings:_settings changed:_changed];
    sheet->_editingID = identifier;
    [self.navigationController pushViewController:sheet animated:YES];
}
- (void)tableView:(UITableView *)tableView accessoryButtonTappedForRowWithIndexPath:(NSIndexPath *)path {
    if (path.row > 0) [self edit:XSColorPalettes.shared.palettes[(NSUInteger)path.row - 1].identifier];
}
- (void)askName:(NSString *)title initial:(NSString *)initial save:(void (^)(NSString *))save {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f) { f.text = initial; f.placeholder = @"Name"; }];
    [a addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Sichern" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *name = [a.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (name.length) save(name);
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)createFrom:(XSColorPalette *)source {
    [self askName:@"Neue Farbpalette" initial:source ? [source.name stringByAppendingString:@" Kopie"] : @"Meine Farben" save:^(NSString *name) {
        NSArray *rgb = source.rgb ?: @[@0x000000, @0x3333cc, @0xff0000, @0x008000, @0xff8000, @0x808080];
        XSColorPalette *p = [[XSColorPalette alloc] initWithID:NSUUID.UUID.UUIDString name:name rgb:rgb];
        [XSColorPalettes.shared put:p];
        [self select:p];
        [self edit:p.identifier];
    }];
}
- (void)update:(NSString *)name rgb:(NSArray<NSNumber *> *)rgb {
    XSColorPalette *p = [[XSColorPalette alloc] initWithID:_editingID name:name rgb:rgb];
    [XSColorPalettes.shared put:p];
    if ([_settings.colorPalette.identifier isEqualToString:_editingID]) [self select:p];
    self.title = name;
    [self.tableView reloadData];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (!_editingID) {
        if (path.section == 0) [self select:path.row == 0 ? nil : XSColorPalettes.shared.palettes[(NSUInteger)path.row - 1]];
        else if (path.section == 2) {
            if (path.row == 2) { XSColorPalettes.shared.defaultID = @""; [tableView reloadData]; return; }
            XSColorPalette *source = _settings.colorPalette;
            if (path.row == 1 && !source) {
                NSMutableArray *rgb = [NSMutableArray new];
                for (UIColor *c in [_settings colorsFor:XSToolPen]) {
                    CGFloat r, g, b, a; [c getRed:&r green:&g blue:&b alpha:&a];
                    [rgb addObject:@(((unsigned)lround(r * 255) << 16) | ((unsigned)lround(g * 255) << 8) | (unsigned)lround(b * 255))];
                }
                source = [[XSColorPalette alloc] initWithID:@"" name:@"Werkzeugfarben" rgb:rgb];
            }
            [self createFrom:path.row == 1 ? source : nil];
        }
        return;
    }
    XSColorPalette *p = [self edited];
    if (path.section == 0) {
        if (path.row == 0) [self askName:@"Palette umbenennen" initial:p.name save:^(NSString *name) { [self update:name rgb:p.rgb]; }];
        else if (path.row == 1) [self createFrom:p];
        else if (path.row == 2 || path.row == 4) {
            XSColorPalettes.shared.defaultID = path.row == 2 ? p.identifier : @"";
            [tableView reloadData];
        } else {
            UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Palette löschen?"
                message:@"In bereits geöffneten und gespeicherten Dokumenten bleibt die Palette erhalten." preferredStyle:UIAlertControllerStyleAlert];
            [a addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:nil]];
            [a addAction:[UIAlertAction actionWithTitle:@"Löschen" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
                [XSColorPalettes.shared remove:p.identifier];
            }]];
            [self presentViewController:a animated:YES completion:nil];
        }
    } else if (path.row == (NSInteger)p.rgb.count + 1) {
        NSMutableArray *rgb = [p.rgb mutableCopy];
        for (NSNumber *n in @[@0x000000, @0x3333cc, @0xff0000, @0x008000, @0xff8000, @0x808080, @0xffff00,
                              @0x00c0ff, @0x800080, @0x8b4513, @0xff55ff, @0x00ff00, @0x008080, @0xffffff])
            if (![rgb containsObject:n]) [rgb addObject:n];
        [self update:p.name rgb:rgb];
    } else {
        _colorIndex = path.row;
        _pickerApplied = NO;
        UIColorPickerViewController *picker = [UIColorPickerViewController new];
        picker.supportsAlpha = NO;
        picker.selectedColor = path.row < (NSInteger)p.rgb.count ? p.colors[(NSUInteger)path.row] : UIColor.blackColor;
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
        picker.presentationController.delegate = self;
    }
}
- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
    if ([presentationController.presentedViewController isKindOfClass:UIColorPickerViewController.class])
        [self colorPickerViewControllerDidFinish:(UIColorPickerViewController *)presentationController.presentedViewController];
}
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)picker {
    if (_pickerApplied) return;
    _pickerApplied = YES;
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![picker.selectedColor getRed:&r green:&g blue:&b alpha:&a]) return;
    XSColorPalette *p = [self edited];
    if (!p) return;
    NSMutableArray *rgb = [p.rgb mutableCopy];
    NSNumber *value = @(((unsigned)lround(r * 255) << 16) | ((unsigned)lround(g * 255) << 8) | (unsigned)lround(b * 255));
    if (_colorIndex < (NSInteger)rgb.count) rgb[(NSUInteger)_colorIndex] = value; else [rgb addObject:value];
    [self update:p.name rgb:rgb];
}
- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)path {
    return _editingID && path.section == 1 && path.row < (NSInteger)[self edited].rgb.count && [self edited].rgb.count > 1;
}
- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)path {
    return _editingID && path.section == 1 && path.row < (NSInteger)[self edited].rgb.count;
}
- (NSIndexPath *)tableView:(UITableView *)tableView targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)source
      toProposedIndexPath:(NSIndexPath *)proposed {
    NSInteger last = (NSInteger)[self edited].rgb.count - 1;
    return [NSIndexPath indexPathForRow:proposed.section == 0 ? 0 : MIN(proposed.row, last) inSection:1];
}
- (void)tableView:(UITableView *)tableView moveRowAtIndexPath:(NSIndexPath *)source toIndexPath:(NSIndexPath *)target {
    XSColorPalette *p = [self edited];
    NSMutableArray *rgb = [p.rgb mutableCopy];
    NSNumber *n = rgb[(NSUInteger)source.row];
    [rgb removeObjectAtIndex:(NSUInteger)source.row];
    [rgb insertObject:n atIndex:(NSUInteger)target.row];
    [self update:p.name rgb:rgb];
}
- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)path {
    if (style != UITableViewCellEditingStyleDelete) return;
    XSColorPalette *p = [self edited];
    if (p.rgb.count <= 1) return;
    NSMutableArray *rgb = [p.rgb mutableCopy];
    [rgb removeObjectAtIndex:(NSUInteger)path.row];
    [self update:p.name rgb:rgb];
}
@end
