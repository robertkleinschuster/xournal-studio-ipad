#import "XSItemCell.h"

#import "XSLibrary.h"
#import "XSThumbnails.h"

@interface XSItemCell () <UITextFieldDelegate>
@end

@implementation XSItemCell {
    UIView *_card;
    UIImageView *_thumb, *_symbol, *_star, *_check, *_sync;
    NSString *_baseLabel;
    UILabel *_name, *_date;
    UITextField *_field;
    void (^_renamed)(NSString *);
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _card = [UIView new];
        _card.backgroundColor = UIColor.tertiarySystemFillColor;
        _card.layer.cornerRadius = 10;
        _card.layer.cornerCurve = kCACornerCurveContinuous;
        _card.clipsToBounds = YES;
        _thumb = [UIImageView new];
        _thumb.contentMode = UIViewContentModeScaleAspectFill;
        _thumb.layer.minificationFilter = kCAFilterTrilinear;
        _symbol = [UIImageView new];
        _symbol.contentMode = UIViewContentModeScaleAspectFit;
        _symbol.tintColor = UIColor.secondaryLabelColor;
        _star = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"star.fill"]];
        _star.tintColor = UIColor.systemYellowColor;
        _check = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.circle.fill"]];
        _check.tintColor = UIColor.tintColor;
        _sync = [UIImageView new];
        _sync.contentMode = UIViewContentModeCenter;
        _sync.backgroundColor = UIColor.systemBackgroundColor;
        _sync.layer.cornerRadius = 12;
        _sync.hidden = YES;
        _name = [UILabel new];
        _name.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        _name.textAlignment = NSTextAlignmentCenter;
        _name.lineBreakMode = NSLineBreakByTruncatingMiddle;
        _date = [UILabel new];
        _date.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
        _date.textColor = UIColor.secondaryLabelColor;
        _date.textAlignment = NSTextAlignmentCenter;
        _field = [UITextField new];
        _field.font = _name.font;
        _field.textAlignment = NSTextAlignmentCenter;
        _field.borderStyle = UITextBorderStyleRoundedRect;
        _field.returnKeyType = UIReturnKeyDone;
        _field.autocorrectionType = UITextAutocorrectionTypeNo;
        _field.delegate = self;
        _field.hidden = YES;
        [_card addSubview:_thumb];
        [_card addSubview:_symbol];
        for (UIView *v in @[_card, _star, _check, _sync, _name, _date, _field]) [self.contentView addSubview:v];
        self.isAccessibilityElement = YES;
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width, h = self.contentView.bounds.size.height;
    CGFloat cardH = h - 44;
    _card.frame = CGRectMake(0, 0, w, cardH);
    _thumb.frame = _card.bounds;
    _symbol.frame = CGRectInset(_card.bounds, w * 0.28, cardH * 0.3);
    _star.frame = CGRectMake(w - 24, 6, 18, 18);
    _check.frame = CGRectMake(6, 6, 24, 24);
    _sync.frame = CGRectMake(w - 30, cardH - 30, 24, 24);
    _name.frame = CGRectMake(0, cardH + 4, w, 20);
    _date.frame = CGRectMake(0, cardH + 24, w, 16);
    _field.frame = CGRectMake(0, cardH + 2, w, 28);
}

- (void)setSelected:(BOOL)selected {
    [super setSelected:selected];
    [self updateCheck];
}

- (void)updateCheck {
    UICollectionView *cv = (UICollectionView *)self.superview;
    BOOL editing = [cv isKindOfClass:UICollectionView.class] && cv.editing;
    _check.hidden = !(editing && self.selected);
    _card.layer.borderWidth = editing && self.selected ? 3 : 0;
    _card.layer.borderColor = UIColor.tintColor.CGColor;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    _item = nil;
    _thumb.image = nil;
    [self endRenaming:NO];
}

- (void)showItem:(XSItem *)item favorite:(BOOL)favorite {
    _item = item;
    _name.text = item.name;
    _date.text = item.location ? @"Geöffneter Ordner" : item.kind == XSItemFolder ? @"Ordner"
        : [NSDateFormatter localizedStringFromDate:item.modified dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle];
    _star.hidden = !favorite;
    [self updateCheck];
    NSString *symbol = item.location ? @"externaldrive.fill" : item.kind == XSItemFolder ? @"folder.fill"
                     : item.kind == XSItemOther ? @"doc" : @"doc.text";
    _symbol.image = [UIImage systemImageNamed:symbol];
    _symbol.tintColor = item.kind == XSItemFolder ? UIColor.systemBlueColor : UIColor.secondaryLabelColor;
    _symbol.hidden = NO;
    __weak XSItemCell *weakSelf = self;
    UIImage *thumb = [XSThumbnails.shared thumbnailFor:item ready:^(UIImage *image) {
        XSItemCell *s = weakSelf;
        if (s && s.item == item) { s->_thumb.image = image; s->_symbol.hidden = YES; }
    }];
    if (thumb) { _thumb.image = thumb; _symbol.hidden = YES; }
    _baseLabel = [NSString stringWithFormat:@"%@, %@", item.name, _date.text];
    self.accessibilityLabel = _baseLabel;
}

- (void)showSync:(XSSyncItemState)state {
    NSString *symbol = nil, *word = nil;
    UIColor *color = nil;
    switch (state) {
    case XSSyncItemNone: break;
    case XSSyncItemSynced: symbol = @"checkmark.icloud"; color = UIColor.secondaryLabelColor; word = @"synchronisiert"; break;
    case XSSyncItemPending: symbol = @"arrow.triangle.2.circlepath.icloud"; color = UIColor.systemOrangeColor; word = @"ausstehend"; break;
    case XSSyncItemConflict: symbol = @"exclamationmark.icloud.fill"; color = UIColor.systemRedColor; word = @"Konflikt"; break;
    }
    _sync.hidden = symbol == nil;
    UIImageSymbolConfiguration *size = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold];
    _sync.image = symbol ? [UIImage systemImageNamed:symbol withConfiguration:size] : nil;
    _sync.tintColor = color;
    self.accessibilityLabel = word && _baseLabel ? [NSString stringWithFormat:@"%@, %@", _baseLabel, word] : _baseLabel;
}

- (BOOL)renaming { return !_field.hidden; }

- (void)beginRenaming:(void (^)(NSString *))done {
    _renamed = [done copy];
    _field.text = _item.name;
    _field.hidden = NO;
    _name.hidden = YES;
    [_field becomeFirstResponder];
    [_field selectAll:nil];
}

- (void)endRenaming:(BOOL)commit {
    if (_field.hidden) return;
    void (^done)(NSString *) = _renamed;
    _renamed = nil;
    _field.hidden = YES;
    _name.hidden = NO;
    [_field resignFirstResponder];
    if (done) done(commit ? _field.text : nil);
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [self endRenaming:YES];
    return NO;
}

- (void)textFieldDidEndEditing:(UITextField *)textField { [self endRenaming:YES]; }

@end
