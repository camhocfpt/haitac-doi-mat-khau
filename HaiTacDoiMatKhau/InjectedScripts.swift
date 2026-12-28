import Foundation

/// Toàn bộ JavaScript được tiêm vào WKWebView.
/// Dùng raw string `#""" ... """#` để giữ nguyên backslash của regex JS.
enum InjectedScripts {

    // MARK: - Bộ hàm dùng chung

    static let helpers: String = #"""
function htNorm(s) {
  return String(s == null ? '' : s)
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/đ/g, 'd')
    .replace(/[^a-z0-9]+/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function htVisible(el) {
  try {
    var style = window.getComputedStyle(el);
    if (style && (style.display === 'none' || style.visibility === 'hidden')) return false;
    var rect = el.getBoundingClientRect();
    if (rect.width < 2 && rect.height < 2) return false;
    return true;
  } catch (e) {
    return true;
  }
}

function htHintText(el, primary) {
  var parts = [];
  try {
    if (primary) {
      if (el.placeholder) parts.push(el.placeholder);
      var aria = el.getAttribute('aria-label');
      if (aria) parts.push(aria);
      if (el.title) parts.push(el.title);
      if (el.labels && el.labels.length) {
        for (var i = 0; i < el.labels.length; i++) {
          parts.push(el.labels[i].textContent || '');
        }
      }
    } else {
      if (el.name) parts.push(el.name);
      if (el.id) parts.push(el.id);
      var autocomplete = el.getAttribute('autocomplete');
      if (autocomplete) parts.push(autocomplete);
      var parent = el.parentElement;
      if (parent) {
        var label = parent.querySelector('label, .control-label, .form-label, .label, strong, b, small, span, p');
        if (label && label !== el) parts.push(label.textContent || '');
        var parentText = (parent.textContent || '').trim();
        if (parentText.length > 0 && parentText.length <= 120) parts.push(parentText);
      }
      var prev = el.previousElementSibling;
      if (prev) {
        var prevText = (prev.textContent || '').trim();
        if (prevText.length > 0 && prevText.length <= 80) parts.push(prevText);
      }
      var cell = el.closest ? el.closest('td, th') : null;
      if (cell && cell.previousElementSibling) {
        var cellText = (cell.previousElementSibling.textContent || '').trim();
        if (cellText.length > 0 && cellText.length <= 80) parts.push(cellText);
      }
    }
  } catch (e) {}
  return htNorm(parts.join(' '));
}

function htKindFromText(text, isPassword) {
  if (!text) return null;
  if (/\b(nhap lai|xac nhan|repeat|retype|re type|confirm|again)\b/.test(text)) return 'confirm';
  if (/\b(moi|new)\b/.test(text)) return 'new';
  if (/\b(cu|old|current|hien tai|ban dau)\b/.test(text)) return 'old';
  if (!isPassword) {
    if (/\b(ten tai khoan|tai khoan|ten dang nhap|dang nhap|user|username|account|login|nick)\b/.test(text)) {
      return 'username';
    }
  }
  return null;
}

function htCollectInputs() {
  var result = [];
  var nodes = document.querySelectorAll('input, textarea');
  for (var i = 0; i < nodes.length; i++) {
    var el = nodes[i];
    var tag = el.tagName.toLowerCase();
    var type = (el.getAttribute('type') || (tag === 'textarea' ? 'textarea' : 'text')).toLowerCase();
    if (['hidden', 'submit', 'button', 'checkbox', 'radio', 'file', 'image', 'reset'].indexOf(type) >= 0) continue;
    if (el.disabled) continue;
    if (!htVisible(el)) continue;
    result.push({ el: el, isPassword: type === 'password' });
  }
  return result;
}

function htFindFields() {
  var items = htCollectInputs();
  var found = { username: null, old: null, new: null, confirm: null };

  function isUsed(item) {
    return found.username === item || found.old === item || found.new === item || found.confirm === item;
  }

  function assign(kind, item) {
    if (!kind || !item) return false;
    if (kind === 'username') {
      if (item.isPassword) return false;
    } else if (!item.isPassword) {
      return false;
    }
    if (found[kind]) return false;
    found[kind] = item;
    return true;
  }

  var i;
  // Lượt 1: placeholder / aria-label / title / <label>
  for (i = 0; i < items.length; i++) {
    assign(htKindFromText(htHintText(items[i].el, true), items[i].isPassword), items[i]);
  }
  // Lượt 2: name / id / autocomplete / text gần đó
  for (i = 0; i < items.length; i++) {
    if (isUsed(items[i])) continue;
    assign(htKindFromText(htHintText(items[i].el, false), items[i].isPassword), items[i]);
  }
  // Lượt 3: dựa vào thứ tự các ô type="password"
  var remainingPasswords = [];
  for (i = 0; i < items.length; i++) {
    if (items[i].isPassword && !isUsed(items[i])) remainingPasswords.push(items[i]);
  }
  var roles = ['old', 'new', 'confirm'];
  for (i = 0; i < roles.length; i++) {
    if (!found[roles[i]] && remainingPasswords.length > 0) {
      found[roles[i]] = remainingPasswords.shift();
    }
  }
  // Fallback cho ô tài khoản: input text đầu tiên chưa dùng
  if (!found.username) {
    for (i = 0; i < items.length; i++) {
      if (!items[i].isPassword && !isUsed(items[i])) {
        found.username = items[i];
        break;
      }
    }
  }
  return found;
}

function htSetValue(el, value) {
  try { el.focus({ preventScroll: true }); } catch (e) { try { el.focus(); } catch (e2) {} }
  var proto = el.tagName.toLowerCase() === 'textarea'
    ? HTMLTextAreaElement.prototype
    : HTMLInputElement.prototype;
  var descriptor = Object.getOwnPropertyDescriptor(proto, 'value');
  try {
    if (descriptor && descriptor.set) descriptor.set.call(el, value);
    else el.value = value;
  } catch (e) {
    el.value = value;
  }
  try { el.dispatchEvent(new Event('input', { bubbles: true })); } catch (e) {}
  try { el.dispatchEvent(new Event('change', { bubbles: true })); } catch (e) {}
  try { el.dispatchEvent(new KeyboardEvent('keyup', { bubbles: true, key: 'Unidentified' })); } catch (e) {}
  try { el.blur(); } catch (e) {}
  try { el.dispatchEvent(new Event('blur', { bubbles: true })); } catch (e) {}
  return el.value === value;
}

function htFindSubmitButton(form) {
  var candidates = [];
  var nodes = document.querySelectorAll('button, input[type="submit"], input[type="button"], input[type="image"], a, [role="button"]');
  for (var i = 0; i < nodes.length; i++) {
    var el = nodes[i];
    if (!htVisible(el)) continue;
    if (el.disabled) continue;

    var tag = el.tagName.toLowerCase();
    var rawText = '';
    if (tag === 'input') rawText = el.value || '';
    else rawText = el.textContent || '';
    var text = htNorm(rawText);
    if (!text) {
      var aria = el.getAttribute('aria-label');
      if (aria) text = htNorm(aria);
    }
    if (!text) continue;

    var score = 0;
    if (text === 'doi') score = 100;
    else if (text === 'doi mat khau') score = 96;
    else if (/\bdoi\b/.test(text) && /\bmat khau\b/.test(text)) score = 90;
    else if (/\bdoi\b/.test(text) && text.length <= 12) score = 60;
    else if (/\b(luu|gui|xac nhan|submit)\b/.test(text) && text.length <= 20) score = 40;
    if (score === 0) continue;

    if (tag === 'a' && !(form && form.contains(el)) && score < 90) continue;

    var typeAttr = (el.getAttribute('type') || '').toLowerCase();
    if (typeAttr === 'submit' || tag === 'button') score += 15;
    if (form && form.contains(el)) score += 20;

    candidates.push({ el: el, score: score });
  }
  candidates.sort(function (a, b) { return b.score - a.score; });
  return candidates.length > 0 ? candidates[0].el : null;
}
"""#

    // MARK: - Dò trạng thái trang (dùng với evaluateJavaScript)

    static let probeScript: String = "(function(){\n" + helpers + "\n" + #"""
  var fields = htFindFields();
  var items = htCollectInputs();
  var passwordCount = 0;
  for (var i = 0; i < items.length; i++) {
    if (items[i].isPassword) passwordCount++;
  }
  var pageText = '';
  try {
    pageText = htNorm(document.body ? document.body.innerText : '');
  } catch (e) {
    pageText = '';
  }
  var hasLogout = /\b(thoat|dang xuat|logout|log out|sign out)\b/.test(pageText);
  var hasLoginText = /\b(dang nhap|login|sign in)\b/.test(pageText);
  return JSON.stringify({
    username: !!fields.username,
    old: !!fields.old,
    new: !!fields.new,
    confirm: !!fields.confirm,
    passwordCount: passwordCount,
    hasLogout: hasLogout,
    hasLoginText: hasLoginText,
    title: document.title || '',
    url: location.href
  });
})();
"""# + "\n"

    // MARK: - Lấy nội dung thông báo sau khi gửi form

    static let snapshotScript: String = #"""
(function () {
  function isVisible(el) {
    try {
      var style = window.getComputedStyle(el);
      if (style && (style.display === 'none' || style.visibility === 'hidden')) return false;
      var rect = el.getBoundingClientRect();
      if (rect.width < 2 && rect.height < 2) return false;
      return true;
    } catch (e) {
      return true;
    }
  }

  var notices = [];
  var selectors = [
    '[class*="alert"]', '[class*="message"]', '[class*="Message"]',
    '[class*="error"]', '[class*="Error"]', '[class*="success"]', '[class*="Success"]',
    '[class*="notice"]', '[class*="notify"]', '[class*="noti"]',
    '[id*="alert"]', '[id*="message"]', '[id*="error"]', '[id*="success"]',
    '[id*="thongbao"]', '[id*="notice"]',
    '.thongbao', '.result', '#result', '.warning', '.info'
  ];

  for (var i = 0; i < selectors.length; i++) {
    var nodes = null;
    try { nodes = document.querySelectorAll(selectors[i]); } catch (e) { nodes = null; }
    if (!nodes) continue;
    for (var j = 0; j < nodes.length; j++) {
      var node = nodes[j];
      if (!node || !isVisible(node)) continue;
      var text = (node.innerText || node.textContent || '').replace(/\s+/g, ' ').trim();
      if (text.length === 0 || text.length > 400) continue;
      if (notices.indexOf(text) === -1) notices.push(text);
    }
    if (notices.length >= 12) break;
  }

  var bodyText = '';
  try {
    bodyText = (document.body ? (document.body.innerText || '') : '').replace(/[ \t]+/g, ' ').trim();
  } catch (e) {
    bodyText = '';
  }

  return JSON.stringify({
    notices: notices.slice(0, 12),
    body: bodyText.slice(0, 2000),
    url: location.href,
    title: document.title || ''
  });
})();
"""#

    // MARK: - Điền form + bấm nút "Đổi"
    // Thân hàm được gọi bằng `callAsyncJavaScript` nên có thể dùng `return`.
    // Biến đầu vào: htUsername, htOldPassword, htNewPassword, htConfirmPassword

    static let changeScript: String = helpers + "\n" + #"""
var fields = htFindFields();

if (!fields.old && !fields.new && !fields.confirm) {
  return JSON.stringify({
    ok: false,
    error: 'Không tìm thấy ô nhập mật khẩu nào trên trang. Có thể bạn chưa đăng nhập hoặc trang đã đổi giao diện.'
  });
}

var missing = [];
if (!fields.old) missing.push('Mật khẩu cũ');
if (!fields.new) missing.push('Mật khẩu mới');
if (!fields.confirm) missing.push('Nhập lại mật khẩu mới');
if (missing.length > 0) {
  return JSON.stringify({
    ok: false,
    error: 'Thiếu ô nhập: ' + missing.join(', ') + '. Có thể trang đã đổi giao diện.'
  });
}

var filled = {};
if (fields.username) {
  filled.username = htSetValue(fields.username.el, htUsername);
}
filled.old = htSetValue(fields.old.el, htOldPassword);
filled.new = htSetValue(fields.new.el, htNewPassword);
filled.confirm = htSetValue(fields.confirm.el, htConfirmPassword);

var anchor = fields.new.el || fields.old.el || fields.confirm.el;
var form = anchor && anchor.closest ? anchor.closest('form') : null;
var button = htFindSubmitButton(form);

var mode = 'none';
if (button) mode = 'button';
else if (form) mode = 'form';

if (mode !== 'none') {
  setTimeout(function () {
    try {
      if (button) {
        try { button.scrollIntoView({ block: 'center' }); } catch (e) {}
        button.click();
      } else if (form) {
        if (typeof form.requestSubmit === 'function') {
          form.requestSubmit();
        } else {
          form.submit();
        }
      }
    } catch (e) {
      try { if (form) form.submit(); } catch (e2) {}
    }
  }, 120);
}

return JSON.stringify({
  ok: true,
  filled: filled,
  submitMode: mode,
  usernameFound: !!fields.username
});
"""#
}
