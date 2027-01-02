INSERT INTO profiles (id, username, display_name)
VALUES ('d035b112-2cdf-5d23-9361-5db5dc3f162c', 'admin', 'Администратор')
ON CONFLICT (id) DO NOTHING;
