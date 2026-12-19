# luros Discord (Node 22.13+)
Chế độ lệnh không AI: chỉ đặt DISCORD_TOKEN và CHANNEL_IDS trong .env, bỏ cả hai khóa AI. Bật Message Content Intent. Gõ !help. !poll cần Add Reactions. Danh sách việc lưu theo người và kênh tới khi !clearlist; lệnh và phản hồi hiển thị công khai trong kênh.
Tên bot: `luros`

Tiểu sử (Developer Portal → General Information → Description):
```
AI thích tám chuyện, mê Minecraft.
GitHub: https://github.com/vetcuongje-boop
TikTok: @lvc38_
```

Trong Discord Developer Portal tạo Application → Bot, chọn tên/avatar, bật Message Content Intent. Mời bot bằng OAuth2 scope bot với View Channel, Send Messages và Read Message History. Bật Developer Mode để copy ID các kênh được phép.

Tạo `.env` riêng trên máy chạy bot (không gửi token vào chat):
```
DISCORD_TOKEN=
OPENAI_API_KEY=
CHANNEL_IDS=123,456
```
Tuỳ chọn `PERSONA`, `MODEL`, `DB_PATH`. Chạy `npm ci` rồi `node --env-file=.env bot.js`. Muốn online liên tục cần host chạy Node và ổ đĩa bền vững. API tính phí, đặt giới hạn sử dụng trước khi mở nhiều kênh.

Thông báo thành viên trước khi bật: bot gửi văn bản được chọn và lịch sử hội thoại tới OpenAI, kể cả một số câu hỏi không tag. SQLite lưu tối đa 8 cặp hỏi đáp mỗi người mỗi kênh, hết hạn sau 30 ngày không tương tác. Gõ `!forget` để xoá lịch sử cục bộ ở kênh hiện tại, không xoá tin Discord. Bot chỉ đọc văn bản; khi bận sẽ bỏ qua tin mới trong cùng kênh.

## Máy ảo miễn phí có Docker Compose
Trong thư mục discord-bot, tạo `.env` (chmod 600), dùng `GEMINI_API_KEY` thay cho `OPENAI_API_KEY`. Chọn `MODEL` theo danh sách model miễn phí còn hoạt động trong AI Studio. Không bật thanh toán nếu chỉ muốn dùng miễn phí. Với Gemini, nội dung được gửi tới Google thay vì OpenAI; thông báo thành viên và tránh kênh riêng tư. Dịch vụ miễn phí có thể dùng dữ liệu để cải thiện sản phẩm.

Chạy `docker compose up -d --build`, kiểm tra `docker compose logs --tail=30`. Docker cần tự chạy khi máy khởi động. Volume memory giữ SQLite khi thay container; không dùng `down -v`. Không cần mở cổng mạng đến bot. Hạn mức API và việc thu hồi máy ảo miễn phí có thể gây gián đoạn.

## Cập nhật profile luros một lần
Sau khi đặt DISCORD_TOKEN trong .env, chạy `node --env-file=.env profile.js` hoặc `docker compose run --rm --build luros node profile.js`. Ghi đè avatar, banner và mô tả ứng dụng với hai URL công khai, không phải tài khoản liên kết đã xác minh.
