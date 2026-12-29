-- Вендорено дословно из LazyVim/starter -- намеренно пустая точка
-- расширения, а не пробел в этой работе (см. дизайн-документ).
-- Апстримные комментарии ниже оставлены на английском как есть.
-- Options are automatically loaded before lazy.nvim startup
-- Default options that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/options.lua
-- Add any additional options here

-- Команды нормального режима в русской раскладке: с langmap нажатие "й" действует
-- как "q", "ш" как "i" и так далее, так что для навигации и правки не нужно
-- переключать раскладку (просили 2026-10-20). Только буквы: записи для знаков
-- препинания требуют экранирования и нужны редко. Режим вставки по-прежнему
-- печатает по-русски.
vim.o.langmap = "ФИСВУАПРШОЛДЬТЩЗЙКЫЕГМЦЧНЯ;ABCDEFGHIJKLMNOPQRSTUVWXYZ,фисвуапршолдьтщзйкыегмцчня;abcdefghijklmnopqrstuvwxyz"

-- Автоопределение русских кодировок Windows (CP1251) и KOI8-R при открытии
-- старых текстовых файлов, не только UTF-8/latin1 (запрошено 2026-12-29).
vim.o.fileencodings = "ucs-bom,utf-8,cp1251,koi8-r,default,latin1"
