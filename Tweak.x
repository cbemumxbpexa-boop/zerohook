#import <Foundation/Foundation.h>

// 1. 突破 GeoServices 地区判定 (系统核心地理定位)
%hook GEOCountryConfiguration

- (NSString *)countryCode {
    return @"US";
}

- (NSString *)defaultCountryCode {
    return @"US";
}

- (BOOL)countryCode:(id)arg1 isCurrentCountryCode:(id)arg2 {
    return YES;
}

%end

// 2. 突破 NetworkServiceProxy 本地支持判定 (专用代理核心管理器)
%hook NSPManager

- (BOOL)isPrivacyProxySupportedInCurrentRegion {
    return YES;
}

- (BOOL)isPrivacyProxySupported {
    return YES;
}

- (BOOL)isPrivacyProxyAllowed {
    return YES;
}

%end

%hook NSPPrivacyProxyPolicy

- (BOOL)isPrivacyProxyAllowed {
    return YES;
}

%end

// 3. 突破 CoreTelephony 基带 SIM 卡判定 (拦截 MCC 460)
%hook CoreTelephonyClient

- (id)copyMobileCountryCode:(id)arg1 error:(id *)arg2 {
    return @"310"; // 美国移动国家码
}

- (id)copyISOCountryCode:(id)arg1 error:(id *)arg2 {
    return @"us";  // 美国 ISO 缩写
}

%end

%hook CTCarrier

- (NSString *)isoCountryCode {
    return @"us";
}

- (NSString *)mobileCountryCode {
    return @"310";
}

- (NSString *)mobileNetworkCode {
    return @"410";
}

%end
