#import "IPSDevHubVC.h"
#import "IPSHubClient.h"
#import "RoyalTheme.h"
#import "RoyalIcon.h"

@interface IPSDevHubVC () <UITableViewDataSource, UITableViewDelegate, UIAlertViewDelegate>
@end

@implementation IPSDevHubVC {
    RoyalGlassView *_headerCard;
    UISegmentedControl *_tabs;
    UITableView *_table;
    UITextView *_console;
    UIView *_actionBar;
    UITextField *_apiURLField;
    UISegmentedControl *_apiMethodCtrl;

    NSArray *_projects;
    NSArray *_servers;
    NSString *_selectedPath;
    UIAlertView *_gitConfirm;
    NSString *_pendingGitOp;
}

- (void)dealloc {
    [_headerCard release];
    [_tabs release];
    [_table release];
    [_console release];
    [_actionBar release];
    [_apiURLField release];
    [_apiMethodCtrl release];
    [_projects release];
    [_servers release];
    [_selectedPath release];
    [_pendingGitOp release];
    _gitConfirm.delegate = nil;
    [_gitConfirm release];
    [super dealloc];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Developer Hub";
    self.view.backgroundColor = [UIColor clearColor];

    _headerCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleCard];
    [self.view addSubview:_headerCard];

    UILabel *eb = [RoyalTheme eyebrowLabelWithFrame:CGRectMake(18, 12, 240, 12) text:@"REPOSITORIES, BUILDS & API"];
    eb.tag = 101;
    [_headerCard addSubview:eb];

    UILabel *title = [RoyalTheme labelWithFrame:CGRectMake(18, 25, 240, 28)
                                           font:[RoyalTheme fontSerifDisplay:23]
                                          color:[RoyalTheme textPrimary]];
    title.text = @"Developer Hub";
    title.tag = 102;
    [_headerCard addSubview:title];

    _tabs = [[UISegmentedControl alloc] initWithItems:[NSArray arrayWithObjects:@"Projects", @"Git & Build", @"Servers & Logs", @"API Tester", nil]];
    _tabs.selectedSegmentIndex = 0;
    _tabs.tintColor = [RoyalTheme accentGold];
    if ([_tabs respondsToSelector:@selector(setTitleTextAttributes:forState:)]) {
        NSDictionary *norm = [NSDictionary dictionaryWithObject:[RoyalTheme textPrimary] forKey:UITextAttributeTextColor];
        NSDictionary *sel = [NSDictionary dictionaryWithObject:[RoyalTheme textOnGold] forKey:UITextAttributeTextColor];
        [_tabs setTitleTextAttributes:norm forState:UIControlStateNormal];
        [_tabs setTitleTextAttributes:sel forState:UIControlStateSelected];
    }
    [_tabs addTarget:self action:@selector(tabChanged) forControlEvents:UIControlEventValueChanged];
    [_headerCard addSubview:_tabs];

    _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _table.backgroundColor = [UIColor colorWithRed:0.996 green:0.988 blue:0.973 alpha:0.92];
    _table.separatorColor = [RoyalTheme borderSubtle];
    _table.dataSource = self;
    _table.delegate = self;
    _table.layer.cornerRadius = 13.0;
    _table.layer.borderWidth = 1.0;
    _table.layer.borderColor = [RoyalTheme borderGold].CGColor;
    [self.view addSubview:_table];

    _actionBar = [[UIView alloc] initWithFrame:CGRectZero];
    [self.view addSubview:_actionBar];

    _apiMethodCtrl = [[UISegmentedControl alloc] initWithItems:[NSArray arrayWithObjects:@"GET", @"POST", @"PUT", @"DELETE", nil]];
    _apiMethodCtrl.selectedSegmentIndex = 0;
    _apiMethodCtrl.tintColor = [RoyalTheme accentGoldDeep];
    if ([_apiMethodCtrl respondsToSelector:@selector(setTitleTextAttributes:forState:)]) {
        NSDictionary *norm = [NSDictionary dictionaryWithObject:[RoyalTheme textPrimary] forKey:UITextAttributeTextColor];
        NSDictionary *sel = [NSDictionary dictionaryWithObject:[RoyalTheme textOnGold] forKey:UITextAttributeTextColor];
        [_apiMethodCtrl setTitleTextAttributes:norm forState:UIControlStateNormal];
        [_apiMethodCtrl setTitleTextAttributes:sel forState:UIControlStateSelected];
    }
    [self.view addSubview:_apiMethodCtrl];

    _apiURLField = [[RoyalTheme textFieldWithFrame:CGRectZero placeholder:@"http://127.0.0.1:8767/api/v1/health"] retain];
    _apiURLField.text = @"http://127.0.0.1:8767/api/v1/health";
    _apiURLField.font = [RoyalTheme fontMono:12.5];
    [self.view addSubview:_apiURLField];

    _console = [[UITextView alloc] initWithFrame:CGRectZero];
    _console.backgroundColor = [RoyalTheme bgTerminal];
    _console.textColor = [RoyalTheme textOnDark];
    _console.font = [RoyalTheme fontMono:12];
    _console.editable = NO;
    _console.layer.cornerRadius = 13.0;
    _console.layer.borderWidth = 1.0;
    _console.layer.borderColor = [RoyalTheme borderGoldStrong].CGColor;
    _console.text = @"Select a project to inspect Git status, build Python/C/C++, or manage servers.";
    [self.view addSubview:_console];

    [self refreshProjects];
    [self tabChanged];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b = self.view.bounds;
    if (b.size.width <= 0) return;

    CGFloat pad = 18.0;
    CGFloat cw = b.size.width - pad * 2.0;
    CGFloat bottomSafe = 86.0;

    BOOL headerWide = (cw > 620.0);
    CGFloat hdrH = headerWide ? 64.0 : 104.0;
    _headerCard.frame = CGRectMake(pad, 14.0, cw, hdrH);
    [_headerCard viewWithTag:101].frame = CGRectMake(18, 11, 230, 12);
    [_headerCard viewWithTag:102].frame = CGRectMake(18, 24, 230, 28);
    if (headerWide) {
        _tabs.frame = CGRectMake(250, 16, cw - 268, 32);
    } else {
        _tabs.frame = CGRectMake(16, 62, cw - 32, 32);
    }

    NSInteger tab = _tabs.selectedSegmentIndex;
    CGFloat y = 14.0 + hdrH + 12.0;
    CGFloat availH = MAX(140.0, b.size.height - y - bottomSafe);
    BOOL splitWide = (cw > 680.0);

    if (tab == 0) {
        // Finder-inspired split detail in landscape, stacked in portrait
        if (splitWide) {
            CGFloat leftW = floor(cw * 0.42);
            _table.frame = CGRectMake(pad, y, leftW, availH);
            _console.frame = CGRectMake(pad + leftW + 12.0, y, cw - leftW - 12.0, availH);
        } else {
            CGFloat th = floor(availH * 0.46);
            _table.frame = CGRectMake(pad, y, cw, th);
            _console.frame = CGRectMake(pad, y + th + 10.0, cw, availH - th - 10.0);
        }
    } else if (tab == 1) {
        _actionBar.frame = CGRectMake(pad, y, cw, 40.0);
        [self layoutBarButtons];
        _console.frame = CGRectMake(pad, y + 50.0, cw, MAX(120.0, availH - 50.0));
    } else if (tab == 2) {
        if (splitWide) {
            CGFloat leftW = floor(cw * 0.42);
            _table.frame = CGRectMake(pad, y, leftW, availH);
            CGFloat rx = pad + leftW + 12.0;
            CGFloat rw = cw - leftW - 12.0;
            _actionBar.frame = CGRectMake(rx, y, rw, 40.0);
            [self layoutBarButtons];
            _console.frame = CGRectMake(rx, y + 50.0, rw, MAX(120.0, availH - 50.0));
        } else {
            _table.frame = CGRectMake(pad, y, cw, 150.0);
            _actionBar.frame = CGRectMake(pad, y + 158.0, cw, 40.0);
            [self layoutBarButtons];
            _console.frame = CGRectMake(pad, y + 206.0, cw, MAX(110.0, availH - 206.0));
        }
    } else {
        _apiMethodCtrl.frame = CGRectMake(pad, y, 224, 38);
        _apiURLField.frame = CGRectMake(pad + 232, y, MAX(100, cw - 328), 38);
        _actionBar.frame = CGRectMake(pad + cw - 88, y, 88, 38);
        [self layoutBarButtons];
        _console.frame = CGRectMake(pad, y + 48.0, cw, MAX(120.0, availH - 48.0));
    }
}

- (void)layoutBarButtons {
    NSArray *subs = _actionBar.subviews;
    if (subs.count == 0) return;
    CGFloat w = _actionBar.bounds.size.width;
    CGFloat h = _actionBar.bounds.size.height;
    CGFloat bw = (w - (subs.count - 1) * 8.0) / subs.count;
    for (NSUInteger i = 0; i < subs.count; i++) {
        [[subs objectAtIndex:i] setFrame:CGRectMake(i * (bw + 8.0), 0, bw, h)];
    }
}

- (void)tabChanged {
    [RoyalSoundFeedback playTap];
    NSInteger tab = _tabs.selectedSegmentIndex;
    _table.hidden = (tab != 0 && tab != 2);
    _actionBar.hidden = (tab == 0);
    _apiMethodCtrl.hidden = (tab != 3);
    _apiURLField.hidden = (tab != 3);

    for (UIView *v in [_actionBar subviews]) [v removeFromSuperview];
    if (tab == 1) {
        NSArray *titles = [NSArray arrayWithObjects:@"Git Status", @"Git Pull", @"Git Push", @"Run Python", @"Compile C/C++", @"Run Tests", nil];
        for (NSUInteger i = 0; i < titles.count; i++) {
            RoyalButtonStyle st = (i == 1 || i == 2) ? RoyalButtonStyleChampagne : RoyalButtonStylePrimaryGold;
            RoyalButton *b = [RoyalButton buttonWithTitle:[titles objectAtIndex:i] style:st frame:CGRectZero];
            b.tag = (NSInteger)i;
            [b addTarget:self action:@selector(devActionTapped:) forControlEvents:UIControlEventTouchUpInside];
            [_actionBar addSubview:b];
        }
    } else if (tab == 2) {
        [self refreshServers];
        NSArray *titles = [NSArray arrayWithObjects:@"Hub Logs", @"Display Logs", @"GitHub Repos", nil];
        for (NSUInteger i = 0; i < titles.count; i++) {
            RoyalButton *b = [RoyalButton buttonWithTitle:[titles objectAtIndex:i] style:RoyalButtonStyleGlass frame:CGRectZero];
            b.tag = (NSInteger)i;
            [b addTarget:self action:@selector(logsActionTapped:) forControlEvents:UIControlEventTouchUpInside];
            [_actionBar addSubview:b];
        }
    } else if (tab == 3) {
        RoyalButton *send = [RoyalButton buttonWithTitle:@"Send" style:RoyalButtonStylePrimaryGold frame:CGRectZero];
        [send addTarget:self action:@selector(apiSendTapped) forControlEvents:UIControlEventTouchUpInside];
        [_actionBar addSubview:send];
    }
    [self.view setNeedsLayout];
    [_table reloadData];
}

- (void)refreshProjects {
    [[IPSHubClient shared] get:@"/api/v1/dev/projects" completion:^(NSInteger status, NSDictionary *json, NSData *raw, NSError *err) {
        (void)raw; (void)err;
        if (status == 200 && [[json objectForKey:@"ok"] boolValue]) {
            [_projects release];
            _projects = [[json objectForKey:@"projects"] retain];
            if (_projects.count > 0 && !_selectedPath) {
                _selectedPath = [[[_projects objectAtIndex:0] objectForKey:@"path"] copy];
            }
            [_table reloadData];
        }
    }];
}

- (void)refreshServers {
    [[IPSHubClient shared] get:@"/api/v1/dev/servers" completion:^(NSInteger status, NSDictionary *json, NSData *raw, NSError *err) {
        (void)raw; (void)err;
        if (status == 200 && [[json objectForKey:@"ok"] boolValue]) {
            [_servers release];
            _servers = [[json objectForKey:@"servers"] retain];
            [_table reloadData];
        }
    }];
}

- (void)devActionTapped:(UIButton *)sender {
    if (!_selectedPath) { _console.text = @"Select a project in the Projects tab first."; return; }
    NSInteger idx = sender.tag;
    if (idx == 0) {
        [[IPSHubClient shared] post:@"/api/v1/dev/git/info" json:[NSDictionary dictionaryWithObject:_selectedPath forKey:@"path"] completion:^(NSInteger s, NSDictionary *j, NSData *r, NSError *e) {
            (void)s; (void)r; (void)e;
            _console.text = [NSString stringWithFormat:@"Repo: %@\n\nStatus:\n%@\n\nRecent Commits:\n%@\n\nDiff:\n%@",
                             _selectedPath, [j objectForKey:@"status"] ?: @"", [j objectForKey:@"log"] ?: @"", [j objectForKey:@"diff_stat"] ?: @"(clean)"];
        }];
    } else if (idx == 1 || idx == 2) {
        [_pendingGitOp release];
        _pendingGitOp = [(idx == 1 ? @"pull" : @"push") copy];
        [_gitConfirm release];
        _gitConfirm = [[UIAlertView alloc] initWithTitle:@"Confirm Git Action"
                                                 message:[NSString stringWithFormat:@"Run git %@ in %@?", _pendingGitOp, [_selectedPath lastPathComponent]]
                                                delegate:self cancelButtonTitle:@"Cancel" otherButtonTitles:@"Run", nil];
        [_gitConfirm show];
    } else {
        NSString *wf = (idx == 3) ? @"python_run" : ((idx == 4) ? @"c_compile" : @"python_test");
        _console.text = [NSString stringWithFormat:@"Running %@ in %@…", wf, _selectedPath];
        NSDictionary *body = [NSDictionary dictionaryWithObjectsAndKeys:_selectedPath, @"path", wf, @"workflow", nil];
        [[IPSHubClient shared] post:@"/api/v1/dev/workflow" json:body completion:^(NSInteger s, NSDictionary *j, NSData *r, NSError *e) {
            (void)s; (void)r;
            _console.text = [j objectForKey:@"output"] ?: ([j objectForKey:@"error"] ?: e.localizedDescription);
        }];
    }
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (alertView == _gitConfirm && buttonIndex != alertView.cancelButtonIndex && _pendingGitOp && _selectedPath) {
        NSDictionary *body = [NSDictionary dictionaryWithObjectsAndKeys:
            _selectedPath, @"path", _pendingGitOp, @"action", [NSNumber numberWithBool:YES], @"confirmed", nil];
        [[IPSHubClient shared] post:@"/api/v1/dev/git/action" json:body completion:^(NSInteger s, NSDictionary *j, NSData *r, NSError *e) {
            (void)s; (void)r; (void)e;
            _console.text = [j objectForKey:@"output"] ?: ([j objectForKey:@"error"] ?: @"Done");
        }];
    }
}

- (void)logsActionTapped:(UIButton *)sender {
    if (sender.tag == 2) {
        [[IPSHubClient shared] get:@"/api/v1/dev/github" completion:^(NSInteger s, NSDictionary *j, NSData *r, NSError *e) {
            (void)s; (void)r; (void)e;
            if ([[j objectForKey:@"ok"] boolValue]) {
                NSMutableString *out = [NSMutableString stringWithString:@"GitHub Repositories:\n\n"];
                for (NSDictionary *repo in [j objectForKey:@"repos"]) {
                    [out appendFormat:@"• %@ (%@)\n  %@\n", [repo objectForKey:@"nameWithOwner"], [[repo objectForKey:@"isPrivate"] boolValue] ? @"private" : @"public", [repo objectForKey:@"url"]];
                }
                _console.text = out;
            } else {
                _console.text = [j objectForKey:@"error"] ?: @"gh unavailable";
            }
        }];
        return;
    }
    NSString *src = (sender.tag == 0) ? @"hub" : @"display";
    [[IPSHubClient shared] get:[NSString stringWithFormat:@"/api/v1/dev/logs?source=%@", src] completion:^(NSInteger s, NSDictionary *j, NSData *r, NSError *e) {
        (void)s; (void)r; (void)e;
        _console.text = [j objectForKey:@"content"] ?: ([j objectForKey:@"error"] ?: @"No logs");
    }];
}

- (void)apiSendTapped {
    [_apiURLField resignFirstResponder];
    NSString *m = [_apiMethodCtrl titleForSegmentAtIndex:_apiMethodCtrl.selectedSegmentIndex];
    NSDictionary *body = [NSDictionary dictionaryWithObjectsAndKeys:
        _apiURLField.text ?: @"", @"url", m, @"method", nil];
    _console.text = @"Sending HTTP request from MacBook…";
    [[IPSHubClient shared] post:@"/api/v1/dev/api-test" json:body completion:^(NSInteger s, NSDictionary *j, NSData *r, NSError *e) {
        (void)s; (void)r;
        if ([[j objectForKey:@"ok"] boolValue]) {
            _console.text = [NSString stringWithFormat:@"HTTP %@ · %@ ms\n\n%@",
                             [j objectForKey:@"status"], [j objectForKey:@"elapsed_ms"], [j objectForKey:@"body"]];
        } else {
            _console.text = [j objectForKey:@"error"] ?: e.localizedDescription;
        }
    }];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView; (void)section;
    return (_tabs.selectedSegmentIndex == 0) ? (NSInteger)_projects.count : (NSInteger)_servers.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"DevCell"];
    if (!cell) {
        cell = [[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"DevCell"] autorelease];
        cell.backgroundColor = [UIColor colorWithRed:0.996 green:0.988 blue:0.973 alpha:0.92];
        cell.textLabel.font = [RoyalTheme fontUISemibold:14];
        cell.textLabel.textColor = [RoyalTheme textPrimary];
        cell.detailTextLabel.font = [RoyalTheme fontMono:11];
        cell.detailTextLabel.textColor = [RoyalTheme textSecondary];
        UIView *selBg = [[UIView alloc] initWithFrame:CGRectZero];
        selBg.backgroundColor = [RoyalTheme bgChampagne];
        cell.selectedBackgroundView = selBg;
        [selBg release];
    }
    if (_tabs.selectedSegmentIndex == 0) {
        NSDictionary *p = [_projects objectAtIndex:(NSUInteger)indexPath.row];
        NSString *branch = [p objectForKey:@"branch"];
        cell.textLabel.text = [p objectForKey:@"name"];
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@%@ · %@",
                                     [p objectForKey:@"kind"],
                                     (branch && ![branch isKindOfClass:[NSNull class]]) ? [NSString stringWithFormat:@" (%@)", branch] : @"",
                                     [p objectForKey:@"path"]];
        cell.accessoryType = [[p objectForKey:@"path"] isEqualToString:_selectedPath] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    } else {
        NSDictionary *srv = [_servers objectAtIndex:(NSUInteger)indexPath.row];
        BOOL running = [[srv objectForKey:@"running"] boolValue];
        cell.textLabel.text = [NSString stringWithFormat:@"%@ [%@]", [srv objectForKey:@"name"], running ? @"RUNNING" : @"STOPPED"];
        cell.textLabel.textColor = running ? [RoyalTheme statusConnected] : [RoyalTheme textPrimary];
        cell.detailTextLabel.text = [srv objectForKey:@"cmd"];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [RoyalSoundFeedback playTap];
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (_tabs.selectedSegmentIndex == 0) {
        NSDictionary *p = [_projects objectAtIndex:(NSUInteger)indexPath.row];
        [_selectedPath release];
        _selectedPath = [[p objectForKey:@"path"] copy];
        [tableView reloadData];
        [[IPSHubClient shared] post:@"/api/v1/dev/git/info" json:[NSDictionary dictionaryWithObject:_selectedPath forKey:@"path"] completion:^(NSInteger s, NSDictionary *j, NSData *r, NSError *e) {
            (void)s; (void)r; (void)e;
            if ([[j objectForKey:@"ok"] boolValue]) {
                _console.text = [NSString stringWithFormat:@"Selected: %@\n\n%@\n\n%@",
                                 _selectedPath, [j objectForKey:@"status"], [j objectForKey:@"log"]];
            } else {
                _console.text = [NSString stringWithFormat:@"Selected: %@ (%@)", _selectedPath, [p objectForKey:@"kind"]];
            }
        }];
    } else {
        NSDictionary *srv = [_servers objectAtIndex:(NSUInteger)indexPath.row];
        BOOL running = [[srv objectForKey:@"running"] boolValue];
        NSString *act = running ? @"stop" : @"start";
        NSDictionary *body = [NSDictionary dictionaryWithObjectsAndKeys:[srv objectForKey:@"id"], @"id", act, @"action", nil];
        [[IPSHubClient shared] post:@"/api/v1/dev/servers" json:body completion:^(NSInteger s, NSDictionary *j, NSData *r, NSError *e) {
            (void)s; (void)r; (void)e;
            [self refreshServers];
            _console.text = [NSString stringWithFormat:@"Server %@: %@", [srv objectForKey:@"name"], [j objectForKey:@"status"] ?: @"ok"];
        }];
    }
}

@end
