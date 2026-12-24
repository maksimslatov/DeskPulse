#import <Cocoa/Cocoa.h>
#import <dispatch/dispatch.h>

static NSString *const MPLanguageKey = @"DeskPulseLanguage";

static inline NSString *MPLanguage(void) {
    NSString *value = [[NSUserDefaults standardUserDefaults] stringForKey:MPLanguageKey];
    return [value isEqualToString:@"tr"] ? @"tr" : @"en";
}

static inline NSString *MPL(NSString *key) {
    static NSDictionary<NSString *, NSString *> *english;
    static NSDictionary<NSString *, NSString *> *turkish;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        english = @{
            @"windowTitle": @"Task Manager",
            @"storage": @"Storage",
            @"tabProcesses": @"Processes",
            @"tabQuit": @"Quit Apps",
            @"quitSelected": @"Quit Selected",
            @"selectedCount": @"%lu selected",
            @"processCount": @"%lu processes",
            @"protected": @"Protected",
            @"risky": @"Risky",
            @"noProcesses": @"No processes to show.",
            @"confirmTitle": @"Quit selected processes?",
            @"confirmBody": @"Unsaved data may be lost and connections or apps may be interrupted.\n\n%@",
            @"cancel": @"Cancel",
            @"quit": @"Quit",
            @"result": @"%lu requests sent · %lu skipped",
            @"menuTaskManager": @"Task Manager",
            @"menuEdit": @"Edit...",
            @"menuDone": @"Done",
            @"menuLanguage": @"Language",
            @"menuQuit": @"Quit DeskPulse",
            @"editHint": @"Drag to move · Right-click for Done",
        };
        turkish = @{
            @"windowTitle": @"Görev Yöneticisi",
            @"storage": @"Depolama",
            @"tabProcesses": @"Süreçler",
            @"tabQuit": @"Uygulama Kapatma",
            @"quitSelected": @"Seçilenleri Kapat",
            @"selectedCount": @"%lu süreç seçildi",
            @"processCount": @"%lu süreç",
            @"protected": @"Korumalı",
            @"risky": @"Riskli",
            @"noProcesses": @"Gösterilecek süreç yok.",
            @"confirmTitle": @"Seçili süreçler kapatılsın mı?",
            @"confirmBody": @"Kaydedilmemiş veriler kaybolabilir, bağlantılar veya uygulamalar kesilebilir.\n\n%@",
            @"cancel": @"Vazgeç",
            @"quit": @"Kapat",
            @"result": @"%lu istek gönderildi · %lu atlandı",
            @"menuTaskManager": @"Görev Yöneticisi",
            @"menuEdit": @"Düzenle...",
            @"menuDone": @"Bitir",
            @"menuLanguage": @"Dil",
            @"menuQuit": @"DeskPulse’tan Çık",
            @"editHint": @"Taşımak için sürükle · Bitirmek için sağ tık",
        };
    });
    NSDictionary<NSString *, NSString *> *table = [MPLanguage() isEqualToString:@"tr"] ? turkish : english;
    return table[key] ?: key;
}
