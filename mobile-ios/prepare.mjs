import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

process.chdir(fileURLToPath(new URL('.', import.meta.url)));

function update(file, transform) {
    writeFileSync(file, transform(readFileSync(file, 'utf8')));
}

function replace(source, search, replacement) {
    if (!source.includes(search)) throw new Error('Missing template text: ' + search);
    return source.replace(search, () => replacement);
}

function cap(...args) {
    execFileSync(process.execPath, ['node_modules/@capacitor/cli/bin/capacitor', ...args], { stdio: 'inherit' });
}

mkdirSync('www', { recursive: true });
const html = readFileSync('../noori-1.html', 'utf8');
const styles = readFileSync('web/ios.css', 'utf8');
const adaptation = readFileSync('web/ios.js', 'utf8');
writeFileSync('www/index.html', replace(
    replace(html, '</head>', '<style>\n' + styles + '\n</style>\n</head>'),
    '<script>', '<script>\n' + adaptation + '\n</script>\n<script>'
));

const initialize = !existsSync('ios/App/App.xcodeproj/project.pbxproj');
if (initialize) cap('add', 'ios', '--packagemanager', 'SPM');
cap('sync', 'ios');

const app = 'ios/App/App/';
update(app + 'AppDelegate.swift', content =>
    content.split('// University Notes native code')[0].trimEnd() +
    '\n\n// University Notes native code\n' + readFileSync('NativeBridge.swift', 'utf8')
);
update(app + 'Base.lproj/Main.storyboard', content =>
    content.replace('customClass="CAPBridgeViewController" customModule="Capacitor"',
        'customClass="UniversityNotesViewController" customModule="App" customModuleProvider="target"')
);
update(app + 'Info.plist', content =>
    content.includes('NSCameraUsageDescription') ? content : replace(content,
        '<key>LSRequiresIPhoneOS</key>',
        '<key>NSCameraUsageDescription</key>\n\t<string>Scan your study pages and save them as PDFs.</string>\n\t<key>LSRequiresIPhoneOS</key>')
);
if (process.platform === 'darwin') {
    execFileSync('sips', ['-z', '1024', '1024', '../app-icon.png', '--out',
        app + 'Assets.xcassets/AppIcon.appiconset/AppIcon-512@2x.png'], { stdio: 'inherit' });
}
