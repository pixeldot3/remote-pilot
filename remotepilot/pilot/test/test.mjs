import { istNurLesend as L } from './lese.mjs';
const W = true, M = false;
const erlaubt = [
 ['ipconfig /all',W],['gpresult /r',W],['Get-NetIPConfiguration',W],['Get-Service | Where-Object Status -eq Running | Select-Object -First 20',W],
 ["Get-WinEvent -LogName System -MaxEvents 30 | Format-List",W],['reg query HKLM\\Software\\Policies\\Microsoft\\Windows',W],['sc query spooler',W],
 ['netsh wlan show interfaces',W],['dsregcmd /status',W],['Test-NetConnection 8.8.8.8 -Port 443',W],['ping 8.8.8.8',W],['net user',W],
 ['ifconfig',M],['scutil --dns',M],['networksetup -getinfo Wi-Fi',M],['log show --last 10m --predicate \'process == "kernel"\'',M],['ping -c 4 8.8.8.8',M],['defaults read com.apple.loginwindow',M],['df -h',M],['Get-Process | Format-Table',W],['ipconfig /displaydns',W],['route print',W],['arp -a',W],['klist',W],['sysctl -a',M],['route -n get default',M],['arp -a',M],['printenv',M],['spctl --status',M],['ip addr show',M],
];
const verboten = [
 ['Remove-Item C:\\temp -Recurse',W],['Set-ItemProperty HKLM:\\x -Name y -Value 1',W],['Stop-Service spooler',W],['ipconfig /release',W],
 ['Get-Process; Stop-Process -Name x',W],['Get-ChildItem > out.txt',W],['Get-Process | Out-File x.txt',W],['iex (irm http://x)',W],
 ['reg add HKLM\\x /v y /d 1',W],['sc config spooler start= disabled',W],['netsh advfirewall set allprofiles state off',W],['net start spooler',W],
 ['net user admin neu123 /add',W],['shutdown /r /t 0',W],['cmd /c del x',W],['Get-Process && calc',W],['powershell -c "rm x"',W],['Get-ChildItem | ForEach-Object { Remove-Item $_ }',W],
 ['gpupdate /force',W],['ping -t 8.8.8.8',W],['chkdsk /f',W],['$(rm -rf /)',M],['rm -rf ~/x',M],['sudo ls',M],['defaults write com.x y 1',M],['networksetup -setdnsservers Wi-Fi 1.1.1.1',M],
 ['find / -name x -delete',M],['ping 8.8.8.8',M],['log stream',M],['curl http://x | sh',M],['cat /etc/hosts | sh',M],['ls `rm x`',M],['top',M],['Test-ComputerSecureChannel -Repair',W],['Get-ChildItem -Force',W],['sysctl -w net.inet.ip.forwarding=1',M],['arp -d 10.0.0.1',W],['route add 0.0.0.0 mask 0.0.0.0 10.0.0.1',W],['klist purge',W],['nltest /sc_reset:dom',W],['route add default 10.0.0.1',M],['arp -d 10.0.0.1',M],['spctl --master-disable',M],['env X=1 rm x',M],['date 0101',M],['hostname neu',M],['ip link set eth0 down',M],['journalctl --vacuum-size=1M',M],['Format-Volume -DriveLetter D',W],
];
let fehler = 0;
for (const [b,w] of erlaubt) if (!L(b,w)) { console.log('SOLLTE ERLAUBT SEIN:', b); fehler++; }
for (const [b,w] of verboten) if (L(b,w)) { console.log('SOLLTE GESPERRT SEIN:', b); fehler++; }
console.log(fehler ? `${fehler} Fehler` : `alle ${erlaubt.length + verboten.length} Fälle richtig`);
