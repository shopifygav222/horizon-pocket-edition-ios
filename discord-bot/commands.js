import {randomInt} from 'node:crypto';
const help = `**luros • Danh sách lệnh**
Thông tin: !profile · !server · !user · !avatar · !ping · !uptime · !time
Giải trí: !flip · !roll 100 · !pick cơm | phở · !rps kéo · !8ball câu hỏi · !joke
Tiện ích: !calc 12 * 3 · !poll câu hỏi · !todo nội dung · !list · !done 1
Minecraft: !nether X Z · !overworld X Z · !stack 130 · !horizon
Dữ liệu: !forget (xoá lịch sử chat) · !clearlist (xoá việc cá nhân)`;
const pick = items => items[randomInt(items.length)];
export function commands(db) {
  db.exec('CREATE TABLE IF NOT EXISTS tasks(id INTEGER PRIMARY KEY, owner TEXT, task TEXT)');
  return (m,text,owner) => {
    const [name,...args] = text.slice(1).trim().split(/\s+/);
    const arg=args.join(' '), n=Number(arg);
    const tasks=()=>db.prepare('SELECT id,task FROM tasks WHERE owner=? ORDER BY id').all(owner);
    const user=m.mentions.users.first() ?? m.author;
    switch(name.toLowerCase()) {
      case 'help': case 'menu': return help;
      case 'profile': return '**luros** • GitHub: <https://github.com/vetcuongje-boop>\nTikTok: <https://www.tiktok.com/@lvc38_>';
      case 'horizon': return 'https://github.com/vetcuongje-boop/horizon-pocket-edition-ios';
      case 'server': return `${m.guild.name} • ${m.guild.memberCount} thành viên`;
      case 'user': return `${user.username} • ID ${user.id} • Tạo <t:${Math.floor(user.createdTimestamp/1000)}:D>`;
      case 'avatar': return user.displayAvatarURL({size:1024});
      case 'ping': return `Gateway: ${m.client.ws.ping} ms`;
      case 'uptime': return `Đã chạy ${Math.floor(process.uptime()/60)} phút`;
      case 'time': return new Date().toLocaleString('vi-VN',{timeZone:'Asia/Ho_Chi_Minh'});
      case 'flip': return pick(['Sấp','Ngửa']);
      case 'roll': return !arg?'🎲 '+randomInt(1,7):Number.isInteger(n)&&n>0&&n<=1e6?'🎲 '+randomInt(1,n+1):'Chọn số nguyên từ 1 đến 1000000.';
      case 'pick': {
        const choices=arg.split('|').map(x=>x.trim()).filter(Boolean);
        return choices.length>=2?pick(choices).slice(0,500):'Ví dụ: !pick trà | cà phê';
      }
      case '8ball': return arg?pick(['Có vẻ ổn đấy :))','Không nhé','Hỏi lại sau đi','Chắc chắn rồi!']):'Hỏi tao gì đi!';
      case 'joke': return pick(['Creeper không thích tiệc sinh nhật. Nó toàn làm nổ bánh.','Tao đi đào kim cương, thứ duy nhất tao tìm thấy là nút hồi sinh.','Sao lập trình viên ghét rừng? Vì nhiều bug.']);
      case 'rps': {
        const moves=['kéo','búa','bao'], i=moves.indexOf(arg.toLowerCase()), j=randomInt(3);
        return i<0?'Chọn kéo, búa hoặc bao.':`Tao ra ${moves[j]} • ${['Hoà','Mày thắng','Tao thắng'][(i-j+3)%3]}`;
      }
      case 'poll': return arg && arg.length<=300?`📊 **Bình chọn:** ${arg}\n👍 Đồng ý • 👎 Không đồng ý`:'Dùng !poll câu hỏi (tối đa 300 ký tự).';
      case 'calc': {
        const match=arg.match(/^(-?\d+(?:\.\d+)?)\s*([+*/%-])\s*(-?\d+(?:\.\d+)?)$/);
        if(!match)return 'Ví dụ: !calc 2 + 3';
        const a=Number(match[1]), b=Number(match[3]);
        const result={'+':a+b,'-':a-b,'*':a*b,'/':a/b,'%':a%b}[match[2]];
        return Number.isFinite(result)?`= ${result}`:'Phép tính không hợp lệ.';
      }
      case 'nether': case 'overworld': {
        if(args.length!==2||!args.every(x=>Number.isFinite(+x)&&Math.abs(+x)<=3e7))return 'Nhập hai tọa độ X Z.';
        const factor=name.toLowerCase()==='nether'?1/8:8;
        return 'X Z: '+args.map(x=>Math.floor(+x*factor)).join(' ');
      }
      case 'stack': return Number.isSafeInteger(n)&&n>=0&&arg?`${Math.floor(n/64)} stack + ${n%64} món`:'Nhập số lượng vật phẩm.';
      case 'todo':
        if(!arg||arg.length>120||tasks().length>=10)return 'Tối đa 10 việc, mỗi việc 1–120 ký tự.';
        db.prepare('INSERT INTO tasks(owner,task) VALUES(?,?)').run(owner,arg);
        return 'Đã thêm. Xem bằng !list';
      case 'list': return tasks().map((t,i)=>`${i+1}. ${t.task}`).join('\n')||'Danh sách trống.';
      case 'done': {
        const task=tasks()[n-1];
        if(!task)return 'Chọn số thứ tự trong !list.';
        db.prepare('DELETE FROM tasks WHERE owner=? AND id=?').run(owner,task.id);
        return '✅ Xong!';
      }
      case 'clearlist': db.prepare('DELETE FROM tasks WHERE owner=?').run(owner);return 'Đã xoá danh sách.';
      default: return null;
    }
  };
}
