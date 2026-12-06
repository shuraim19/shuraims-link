#import "IPSNetLabVC.h"
#import "IPSHubClient.h"
#import "RoyalTheme.h"
#import "RoyalIcon.h"
#import <ifaddrs.h>
#import <arpa/inet.h>

static NSString *NLFormatBytes(uint64_t bytes) {
    if (bytes < 1024ULL) return [NSString stringWithFormat:@"%llu B", (unsigned long long)bytes];
    if (bytes < 1024ULL * 1024ULL) return [NSString stringWithFormat:@"%.1f KB", bytes / 1024.0];
    if (bytes < 1024ULL * 1024ULL * 1024ULL) return [NSString stringWithFormat:@"%.1f MB", bytes / (1024.0 * 1024.0)];
    return [NSString stringWithFormat:@"%.2f GB", bytes / (1024.0 * 1024.0 * 1024.0)];
}

@implementation IPSNetLabVC {
    RoyalGlassView *_headerCard;
    UISegmentedControl *_tabs;
    RoyalGlassView *_controlsCard;
    UITextField *_targetField;
    UIView *_btnBar;
    UILabel *_eduNote;
    UITextView *_output;
}

- (void)dealloc {
    [_headerCard release];
    [_tabs release];
    [_controlsCard release];
    [_targetField release];
    [_btnBar release];
    [_eduNote release];
    [_output release];
    [super dealloc];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Network Lab";
    self.view.backgroundColor = [UIColor clearColor];

    _headerCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleCard];
    [self.view addSubview:_headerCard];

    UILabel *eb = [RoyalTheme eyebrowLabelWithFrame:CGRectZero text:@"DIAGNOSTICS & SOCKETS"];
    eb.tag = 101;
    [_headerCard addSubview:eb];

    UILabel *title = [RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontSerifDisplay:23] color:[RoyalTheme textPrimary]];
    title.text = @"Network Lab";
    title.tag = 102;
    [_headerCard addSubview:title];

    _tabs = [[UISegmentedControl alloc] initWithItems:[NSArray arrayWithObjects:@"Interfaces", @"Ping & DNS", @"TCP / UDP", @"Throughput", nil]];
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

    _controlsCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStylePanel];
    [self.view addSubview:_controlsCard];

    _targetField = [[RoyalTheme textFieldWithFrame:CGRectZero placeholder:@"Authorized target (127.0.0.1, localhost, example.com)"] retain];
    _targetField.text = @"127.0.0.1";
    _targetField.font = [RoyalTheme fontMono:13];
    [_controlsCard addSubview:_targetField];

    _btnBar = [[UIView alloc] initWithFrame:CGRectZero];
    [_controlsCard addSubview:_btnBar];

    _eduNote = [[RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontUIRegular:12] color:[RoyalTheme textSecondary]] retain];
    _eduNote.numberOfLines = 2;
    [_controlsCard addSubview:_eduNote];

    _output = [[UITextView alloc] initWithFrame:CGRectZero];
    _output.backgroundColor = [RoyalTheme bgTerminal];
    _output.textColor = [RoyalTheme textOnDark];
    _output.font = [RoyalTheme fontMono:12];
    _output.editable = NO;
    _output.layer.cornerRadius = 13.0;
    _output.layer.borderWidth = 1.0;
    _output.layer.borderColor = [RoyalTheme borderGoldStrong].CGColor;
    [self.view addSubview:_output];

    [self tabChanged];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b = self.view.bounds;
    if (b.size.width <= 0) return;

    CGFloat pad = 18.0;
    CGFloat cw = b.size.width - pad * 2.0;
    BOOL wide = (cw > 620.0);

    CGFloat hdrH = wide ? 64.0 : 102.0;
    _headerCard.frame = CGRectMake(pad, 14.0, cw, hdrH);
    [_headerCard viewWithTag:101].frame = CGRectMake(18, 11, 210, 12);
    [_headerCard viewWithTag:102].frame = CGRectMake(18, 24, 210, 28);
    if (wide) {
        _tabs.frame = CGRectMake(234, 16, cw - 252, 32);
    } else {
        _tabs.frame = CGRectMake(16, 60, cw - 32, 32);
    }

    CGFloat ctrlY = 14.0 + hdrH + 10.0;
    CGFloat ctrlH = 132.0;
    _controlsCard.frame = CGRectMake(pad, ctrlY, cw, ctrlH);

    CGFloat inW = cw - 24.0;
    _targetField.frame = CGRectMake(12, 12, inW, 38);
    _btnBar.frame = CGRectMake(12, 56, inW, 36);
    _eduNote.frame = CGRectMake(14, 96, inW - 4, 32);

    NSArray *subs = _btnBar.subviews;
    if (subs.count > 0) {
        CGFloat bw = (inW - (subs.count - 1) * 8.0) / subs.count;
        for (NSUInteger i = 0; i < subs.count; i++) {
            [[subs objectAtIndex:i] setFrame:CGRectMake(i * (bw + 8.0), 0, bw, 36)];
        }
    }

    CGFloat oy = ctrlY + ctrlH + 10.0;
    _output.frame = CGRectMake(pad, oy, cw, MAX(120.0, b.size.height - oy - 86.0));
}

- (void)tabChanged {
    [RoyalSoundFeedback playTap];
    for (UIView *v in [_btnBar subviews]) [v removeFromSuperview];
    NSInteger tab = _tabs.selectedSegmentIndex;
    if (tab == 0) {
        _eduNote.text = @"L3 Network: IP addresses bind interfaces to subnets; routing selects next hops by longest-prefix match.";
        [self addBarButton:@"iPad Interfaces" tag:0 style:RoyalButtonStylePrimaryGold];
        [self addBarButton:@"MacBook Net Info" tag:1 style:RoyalButtonStyleChampagne];
        [self loadInterfaces];
    } else if (tab == 1) {
        _eduNote.text = @"ICMP & DNS: Ping measures L3 RTT & packet loss; DNS resolves hostnames via recursive resolvers.";
        [self addBarButton:@"Ping Target" tag:10 style:RoyalButtonStylePrimaryGold];
        [self addBarButton:@"DNS A Lookup" tag:11 style:RoyalButtonStyleGlass];
        [self addBarButton:@"Authorize Host" tag:12 style:RoyalButtonStyleChampagne];
    } else if (tab == 2) {
        _eduNote.text = @"L4 TCP vs UDP: TCP enforces handshake + ACK ordering; UDP transmits raw datagrams with minimal overhead.";
        [self addBarButton:@"Start Echo" tag:20 style:RoyalButtonStylePrimaryGold];
        [self addBarButton:@"TCP Test" tag:21 style:RoyalButtonStyleGlass];
        [self addBarButton:@"UDP Test" tag:22 style:RoyalButtonStyleGlass];
        [self addBarButton:@"Stop Echo" tag:23 style:RoyalButtonStyleDanger];
    } else {
        _eduNote.text = @"Tunnel Throughput & HTTP: Measures real payload Mbps across USB/Wi-Fi and times L7 responses.";
        [self addBarButton:@"2MB Throughput Test" tag:30 style:RoyalButtonStylePrimaryGold];
        [self addBarButton:@"HTTP Probe" tag:31 style:RoyalButtonStyleChampagne];
    }
    [self.view setNeedsLayout];
}

- (void)addBarButton:(NSString *)title tag:(NSInteger)tag style:(RoyalButtonStyle)style {
    RoyalButton *b = [RoyalButton buttonWithTitle:title style:style frame:CGRectZero];
    b.tag = tag;
    [b addTarget:self action:@selector(actionTapped:) forControlEvents:UIControlEventTouchUpInside];
    [_btnBar addSubview:b];
}

- (NSString *)localIPadInterfaces {
    NSMutableString *s = [NSMutableString stringWithString:@"iPad Local Network Interfaces (getifaddrs):\n"];
    struct ifaddrs *ifaddr = NULL;
    if (getifaddrs(&ifaddr) == 0) {
        for (struct ifaddrs *ifa = ifaddr; ifa != NULL; ifa = ifa->ifa_next) {
            if (!ifa->ifa_addr || ifa->ifa_addr->sa_family != AF_INET) continue;
            char ip[INET_ADDRSTRLEN];
            struct sockaddr_in *sa = (struct sockaddr_in *)ifa->ifa_addr;
            if (inet_ntop(AF_INET, &sa->sin_addr, ip, sizeof(ip))) {
                [s appendFormat:@"  %-8s -> %s\n", ifa->ifa_name, ip];
            }
        }
        freeifaddrs(ifaddr);
    }
    return s;
}

- (void)loadInterfaces {
    NSString *local = [self localIPadInterfaces];
    _output.text = local;
    [[IPSHubClient shared] get:@"/api/v1/net/info" completion:^(NSInteger s, NSDictionary *j, NSData *r, NSError *e) {
        (void)r; (void)e;
        if (s == 200 && [[j objectForKey:@"ok"] boolValue]) {
            NSMutableString *out = [NSMutableString stringWithString:local];
            [out appendString:@"\nMacBook Pro Interfaces:\n"];
            for (NSDictionary *iface in [j objectForKey:@"interfaces"]) {
                NSString *name = [iface objectForKey:@"ifname"] ?: @"?";
                NSString *padded = (name.length >= 10) ? name : [name stringByPaddingToLength:10 withString:@" " startingAtIndex:0];
                for (NSDictionary *ai in [iface objectForKey:@"addr_info"]) {
                    if ([[ai objectForKey:@"family"] isEqualToString:@"inet"]) {
                        [out appendFormat:@"  %@ -> %@/%@\n", padded, [ai objectForKey:@"local"], [ai objectForKey:@"prefixlen"]];
                    }
                }
            }
            [out appendString:@"\nActive Listening Sockets:\n"];
            for (NSString *line in [j objectForKey:@"listening_sockets"]) {
                [out appendFormat:@"  %@\n", line];
            }
            _output.text = out;
        }
    }];
}

- (void)actionTapped:(UIButton *)sender {
    [_targetField resignFirstResponder];
    NSString *target = [_targetField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSInteger tag = sender.tag;

    if (tag == 0 || tag == 1) {
        [self loadInterfaces];
    } else if (tag == 10) {
        _output.text = [NSString stringWithFormat:@"Pinging %@…", target];
        [[IPSHubClient shared] post:@"/api/v1/net/ping" json:[NSDictionary dictionaryWithObject:target forKey:@"target"] completion:^(NSInteger s, NSDictionary *j, NSData *r, NSError *e) {
            (void)s; (void)r;
            _output.text = [j objectForKey:@"output"] ?: ([j objectForKey:@"error"] ?: e.localizedDescription);
        }];
    } else if (tag == 11) {
        _output.text = [NSString stringWithFormat:@"Resolving %@…", target];
        [[IPSHubClient shared] post:@"/api/v1/net/dns" json:[NSDictionary dictionaryWithObject:target forKey:@"domain"] completion:^(NSInteger s, NSDictionary *j, NSData *r, NSError *e) {
            (void)s; (void)r; (void)e;
            _output.text = [NSString stringWithFormat:@"Query: %@ (%@ ms)\n\n%@",
                             target, [j objectForKey:@"elapsed_ms"] ?: @"?", [j objectForKey:@"output"] ?: ([j objectForKey:@"error"] ?: @"")];
        }];
    } else if (tag == 12) {
        [[IPSHubClient shared] post:@"/api/v1/net/authorize" json:[NSDictionary dictionaryWithObject:target forKey:@"target"] completion:^(NSInteger s, NSDictionary *j, NSData *r, NSError *e) {
            (void)s; (void)r; (void)e;
            _output.text = [NSString stringWithFormat:@"Authorized Targets:\n%@", [[j objectForKey:@"authorized_targets"] componentsJoinedByString:@"\n"] ?: ([j objectForKey:@"error"] ?: @"")];
        }];
    } else if (tag == 20) {
        [[IPSHubClient shared] post:@"/api/v1/net/echo" json:[NSDictionary dictionaryWithObject:@"start" forKey:@"action"] completion:^(NSInteger s, NSDictionary *j, NSData *r, NSError *e) {
            (void)s; (void)r; (void)e;
            _output.text = [NSString stringWithFormat:@"TCP & UDP Echo Servers started on 127.0.0.1:%@", [j objectForKey:@"tcp_port"] ?: @"19100"];
        }];
    } else if (tag == 21 || tag == 22) {
        NSString *proto = (tag == 21) ? @"tcp" : @"udp";
        NSDictionary *body = [NSDictionary dictionaryWithObjectsAndKeys:
            proto, @"proto",
            target.length > 0 ? target : @"127.0.0.1", @"host",
            [NSNumber numberWithInt:19100], @"port",
            @"LINK_LAB_PACKET", @"payload",
            nil];
        [[IPSHubClient shared] post:@"/api/v1/net/socket-test" json:body completion:^(NSInteger s, NSDictionary *j, NSData *r, NSError *e) {
            (void)s; (void)r;
            if ([[j objectForKey:@"ok"] boolValue]) {
                _output.text = [NSString stringWithFormat:@"%@ Experiment Success\nRTT: %@ ms\nReply: %@",
                                 [j objectForKey:@"proto"], [j objectForKey:@"rtt_ms"], [j objectForKey:@"reply"]];
            } else {
                _output.text = [NSString stringWithFormat:@"Experiment Error (start Echo Srv first if testing 127.0.0.1:19100):\n%@",
                                 [j objectForKey:@"error"] ?: e.localizedDescription];
            }
        }];
    } else if (tag == 23) {
        [[IPSHubClient shared] post:@"/api/v1/net/echo" json:[NSDictionary dictionaryWithObject:@"stop" forKey:@"action"] completion:^(NSInteger s, NSDictionary *j, NSData *r, NSError *e) {
            (void)s; (void)j; (void)r; (void)e;
            _output.text = @"Echo servers stopped.";
        }];
    } else if (tag == 30) {
        _output.text = @"Measuring real 2 MB payload transfer from MacBook -> iPad…";
        CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
        [[IPSHubClient shared] get:@"/api/v1/net/throughput?kb=2048" completion:^(NSInteger s, NSDictionary *j, NSData *r, NSError *e) {
            (void)j;
            CFAbsoluteTime dt = MAX(0.001, CFAbsoluteTimeGetCurrent() - t0);
            if (s == 200 && r.length > 0) {
                double mbps = ((double)r.length * 8.0) / dt / 1e6;
                _output.text = [NSString stringWithFormat:@"Throughput Benchmark (%@)\nTransferred: %@\nElapsed: %.3f s\nSpeed: %.2f Mbps",
                                 [IPSHubClient shared].transportLabel, NLFormatBytes(r.length), dt, mbps];
            } else {
                _output.text = e ? e.localizedDescription : @"Throughput test failed";
            }
        }];
    } else if (tag == 31) {
        NSString *url = [target hasPrefix:@"http"] ? target : [NSString stringWithFormat:@"http://%@", target];
        _output.text = [NSString stringWithFormat:@"Probing %@…", url];
        [[IPSHubClient shared] post:@"/api/v1/dev/api-test" json:[NSDictionary dictionaryWithObjectsAndKeys:url, @"url", @"GET", @"method", nil] completion:^(NSInteger s, NSDictionary *j, NSData *r, NSError *e) {
            (void)s; (void)r;
            if ([[j objectForKey:@"ok"] boolValue]) {
                _output.text = [NSString stringWithFormat:@"HTTP %@ · %@ ms\n\n%@",
                                 [j objectForKey:@"status"], [j objectForKey:@"elapsed_ms"], [j objectForKey:@"body"]];
            } else {
                _output.text = [j objectForKey:@"error"] ?: e.localizedDescription;
            }
        }];
    }
}

@end
