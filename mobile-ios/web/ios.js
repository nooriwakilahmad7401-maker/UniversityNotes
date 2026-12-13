document.addEventListener('DOMContentLoaded', () => {
    const pdfError = pdfText;
    pdfText = function (key) {
        if (key === 'scanError') return uiText(
            'سکنر پرانیستل نه شو. د آیفون د کامرې اجازه وګورئ.',
            'اسکنر باز نشد. اجازۀ دوربین آیفون را بررسی کنید.',
            'The scanner could not open. Check the iPhone camera permission.'
        );
        if (key === 'scanEmpty') return uiText(
            'کومه پاڼه سکن نه شوه. پاڼه بیا سکن او خوندي کړئ.',
            'صفحه‌ای اسکن نشد. صفحه را دوباره اسکن و ذخیره کنید.',
            'No pages were scanned. Scan and save a page to continue.'
        );
        return pdfError(key);
    };
    backupError = function () {
        alert(uiText(
            'بیک‌اپ بشپړ نه شو. د University Notes د بیک‌اپ فایل او د آیفون تش ځای وګورئ.',
            'پشتیبان کامل نشد. فایل پشتیبان University Notes و فضای خالی آیفون را بررسی کنید.',
            'Backup could not be completed. Check the University Notes backup file and free space.'
        ));
    };
    const sharedPrivacy = renderPrivacy;
    renderPrivacy = function () {
        sharedPrivacy();
        document.getElementById('privacy-policy-content').textContent = uiText(
            'ستاسو نوټونه، د ټولګي معلومات او وارد شوي سندونه په وسیله کې خوندي کېږي. د پاڼو د سکن لپاره، اپ ستاسو په اجازه کامره کاروي. اپ دا معلومات په خپله سرور ته نه لېږي. که فایل په ورېځني فولډر کې خوندي یا له بل اپ سره شریک کړئ، د هغه خدمت د محرمیت تګلاره پلي کېږي. له اپ څخه حذف شوي نوټونه لومړی د کثافاتو برخې ته ځي؛ هلته یې د تل لپاره ړنګولای شئ.',
            'یادداشت‌ها، اطلاعات صنف و اسناد واردشده روی دستگاه ذخیره می‌شوند. برنامه برای اسکن صفحه‌ها با اجازۀ شما از دوربین استفاده می‌کند. برنامه اطلاعات را خودکار به سرور نمی‌فرستد. اگر فایلی را در فضای ابری ذخیره کنید یا با برنامۀ دیگری به اشتراک بگذارید، سیاست همان خدمت اعمال می‌شود. یادداشت‌های حذف‌شده ابتدا به زباله‌دان می‌روند و از آنجا می‌توانید آن‌ها را برای همیشه حذف کنید.',
            'Your notes, class information and imported documents are stored on your device. The app uses the camera with your permission to scan pages. It does not automatically upload this data. If you save a file to a cloud folder or share it with another app, that service handles your copy under its own privacy policy. Deleted notes move to Trash, where you can permanently delete them.'
        );
    };
    renderPrivacy();
});
