enum TokKind {
  ident, number, string,
  // keywords
  kwLocal, kwFunction, kwEnd, kwFor, kwDo, kwIn, kwIf, kwThen, kwElse, kwElseif,
  kwReturn, kwAnd, kwOr, kwNot, kwTrue, kwFalse, kwNil, kwBreak,
  // ops
  plus, minus, star, slash, percent, caret, concat,
  eq, neq, lt, lte, gt, gte, assign,
  dot, colon, comma, semi,
  lparen, rparen, lbrace, rbrace, lbracket, rbracket,
  eof,
}

class Token {
  final TokKind kind;
  final String value;
  final int line;
  const Token(this.kind, this.value, this.line);
  @override
  String toString() => '${kind.name}($value)@$line';
}

class LuaLexer {
  final String src;
  int _pos = 0;
  int _line = 1;
  LuaLexer(this.src);

  List<Token> tokenize() {
    final out = <Token>[];
    while (_pos < src.length) {
      _skipWs();
      if (_pos >= src.length) break;
      final c = src[_pos];
      // Комментарии
      if (c == '-' && _peek(1) == '-') {
        _skipComment();
        continue;
      }
      if (_isDigit(c) || (c == '.' && _isDigit(_peek(1)))) {
        out.add(_readNumber());
        continue;
      }
      if (c == '"' || c == '\'') {
        out.add(_readString(c));
        continue;
      }
      if (_isIdentStart(c)) {
        out.add(_readIdentOrKeyword());
        continue;
      }
      out.add(_readOpOrPunct());
    }
    out.add(Token(TokKind.eof, '', _line));
    return out;
  }

  String? _peek(int off) => _pos + off < src.length ? src[_pos + off] : null;

  void _skipWs() {
    while (_pos < src.length) {
      final c = src[_pos];
      if (c == '\n') { _line++; _pos++; continue; }
      if (c == ' ' || c == '\t' || c == '\r') { _pos++; continue; }
      break;
    }
  }

  void _skipComment() {
    _pos += 2; // --
    if (_peek(0) == '[' && _peek(1) == '[') {
      // длинный комментарий --[[ ... ]]
      _pos += 2;
      while (_pos < src.length) {
        if (src[_pos] == ']' && _peek(1) == ']') { _pos += 2; return; }
        if (src[_pos] == '\n') _line++;
        _pos++;
      }
      return;
    }
    // короткий — до конца строки
    while (_pos < src.length && src[_pos] != '\n') _pos++;
  }

  Token _readNumber() {
    final start = _pos;
    while (_pos < src.length && (_isDigit(src[_pos]) || src[_pos] == '.')) _pos++;
    if (_pos < src.length && (src[_pos] == 'e' || src[_pos] == 'E')) {
      _pos++;
      if (_pos < src.length && (src[_pos] == '+' || src[_pos] == '-')) _pos++;
      while (_pos < src.length && _isDigit(src[_pos])) _pos++;
    }
    return Token(TokKind.number, src.substring(start, _pos), _line);
  }

  Token _readString(String quote) {
    _pos++; // opening
    final buf = StringBuffer();
    while (_pos < src.length && src[_pos] != quote) {
      final c = src[_pos];
      if (c == '\\' && _pos + 1 < src.length) {
        _pos++;
        final e = src[_pos];
        switch (e) {
          case 'n': buf.write('\n'); break;
          case 't': buf.write('\t'); break;
          case 'r': buf.write('\r'); break;
          case '\\': buf.write('\\'); break;
          case '"': buf.write('"'); break;
          case "'": buf.write("'"); break;
          default: buf.write(e);
        }
      } else {
        if (c == '\n') _line++;
        buf.write(c);
      }
      _pos++;
    }
    _pos++; // closing
    return Token(TokKind.string, buf.toString(), _line);
  }

  Token _readIdentOrKeyword() {
    final start = _pos;
    while (_pos < src.length && _isIdentPart(src[_pos])) _pos++;
    final s = src.substring(start, _pos);
    const kw = {
      'local': TokKind.kwLocal, 'function': TokKind.kwFunction,
      'end': TokKind.kwEnd, 'for': TokKind.kwFor, 'do': TokKind.kwDo,
      'in': TokKind.kwIn, 'if': TokKind.kwIf, 'then': TokKind.kwThen,
      'else': TokKind.kwElse, 'elseif': TokKind.kwElseif,
      'return': TokKind.kwReturn, 'and': TokKind.kwAnd, 'or': TokKind.kwOr,
      'not': TokKind.kwNot, 'true': TokKind.kwTrue, 'false': TokKind.kwFalse,
      'nil': TokKind.kwNil, 'break': TokKind.kwBreak,
    };
    final k = kw[s];
    return Token(k ?? TokKind.ident, s, _line);
  }

  Token _readOpOrPunct() {
    final c = src[_pos];
    final c2 = _pos + 1 < src.length ? src[_pos + 1] : '';
    // двойные операторы
    final two = '$c$c2';
    TokKind? twoKind;
    switch (two) {
      case '==': twoKind = TokKind.eq; break;
      case '~=': twoKind = TokKind.neq; break;
      case '<=': twoKind = TokKind.lte; break;
      case '>=': twoKind = TokKind.gte; break;
      case '..': twoKind = TokKind.concat; break;
    }
    if (twoKind != null) {
      _pos += 2;
      return Token(twoKind, two, _line);
    }
    _pos++;
    TokKind k;
    switch (c) {
      case '+': k = TokKind.plus; break;
      case '-': k = TokKind.minus; break;
      case '*': k = TokKind.star; break;
      case '/': k = TokKind.slash; break;
      case '%': k = TokKind.percent; break;
      case '^': k = TokKind.caret; break;
      case '<': k = TokKind.lt; break;
      case '>': k = TokKind.gt; break;
      case '=': k = TokKind.assign; break;
      case '.': k = TokKind.dot; break;
      case ':': k = TokKind.colon; break;
      case ',': k = TokKind.comma; break;
      case ';': k = TokKind.semi; break;
      case '(': k = TokKind.lparen; break;
      case ')': k = TokKind.rparen; break;
      case '{': k = TokKind.lbrace; break;
      case '}': k = TokKind.rbrace; break;
      case '[': k = TokKind.lbracket; break;
      case ']': k = TokKind.rbracket; break;
      default:
        throw FormatException('Unexpected char "$c" at line $_line');
    }
    return Token(k, c, _line);
  }

  bool _isDigit(String? c) => c != null && c.codeUnitAt(0) >= 0x30 && c.codeUnitAt(0) <= 0x39;
  bool _isIdentStart(String? c) =>
      c != null && ((c.codeUnitAt(0) >= 0x41 && c.codeUnitAt(0) <= 0x5A) ||
                    (c.codeUnitAt(0) >= 0x61 && c.codeUnitAt(0) <= 0x7A) || c == '_');
  bool _isIdentPart(String? c) => _isIdentStart(c) || _isDigit(c);
}