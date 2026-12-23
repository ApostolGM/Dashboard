import 'lua_ast.dart';
import 'lua_lexer.dart';

class LuaParseError implements Exception {
  final String message;
  final int line;
  const LuaParseError(this.message, this.line);
  @override
  String toString() => 'LuaParseError(line $line): $message';
}

/// Рекурсивный спуск для подмножества Lua (Roblox-flavored).
class LuaParser {
  final List<Token> tokens;
  int _pos = 0;

  LuaParser._(this.tokens);

  factory LuaParser(String source) =>
      LuaParser._(LuaLexer(source).tokenize());

  Token get _cur => tokens[_pos];
  Token? get _next => _pos + 1 < tokens.length ? tokens[_pos + 1] : null;

  bool _check(TokKind k) => _cur.kind == k;
  bool _checkAny(List<TokKind> ks) => ks.contains(_cur.kind);

  Token _advance() {
    final t = _cur;
    if (_pos < tokens.length - 1) _pos++;
    return t;
  }

  bool _match(TokKind k) {
    if (_cur.kind == k) {
      _advance();
      return true;
    }
    return false;
  }

  Token _expect(TokKind k, String what) {
    if (_cur.kind != k) {
      throw LuaParseError(
        'Ожидалось $what, получено ${_cur.kind.name} "${_cur.value}"',
        _cur.line,
      );
    }
    return _advance();
  }

  // ===== Program / Block =====

  List<Stmt> parseProgram() {
    final out = <Stmt>[];
    while (!_check(TokKind.eof)) {
      out.add(_parseStmt());
    }
    return out;
  }

  List<Stmt> _parseBlock({List<TokKind>? stopAt}) {
    final out = <Stmt>[];
    while (!_check(TokKind.eof) &&
        (stopAt == null || !_checkAny(stopAt))) {
      out.add(_parseStmt());
    }
    return out;
  }

  Stmt _parseStmt() {
    final t = _cur;
    switch (t.kind) {
      case TokKind.semi:
        _advance();
        return _parseStmt(); // пустая ; — пропускаем
      case TokKind.kwLocal:
        return _parseLocal();
      case TokKind.kwFunction:
        return _parseFunction(isLocal: false);
      case TokKind.kwIf:
        return _parseIf();
      case TokKind.kwFor:
        return _parseFor();
      case TokKind.kwDo:
        return _parseDo();
      case TokKind.kwReturn:
        return _parseReturn();
      case TokKind.kwBreak:
        throw LuaParseError('break пока не поддерживается', t.line);
      default:
        return _parseExprOrAssign();
    }
  }

  Stmt _parseLocal() {
    _advance(); // local
    if (_check(TokKind.kwFunction)) {
      return _parseFunction(isLocal: true);
    }
    final names = <String>[_expect(TokKind.ident, 'имя').value];
    while (_match(TokKind.comma)) {
      names.add(_expect(TokKind.ident, 'имя').value);
    }
    final values = <Expr>[];
    if (_match(TokKind.assign)) {
      values.add(_parseExpr());
      while (_match(TokKind.comma)) {
        values.add(_parseExpr());
      }
    }
    return LocalAssign(names, values);
  }

  Stmt _parseFunction({required bool isLocal}) {
    _advance(); // function
    final nameTok = _expect(TokKind.ident, 'имя функции');
    final params = <String>[];
    _expect(TokKind.lparen, '(');
    if (!_check(TokKind.rparen)) {
      params.add(_expect(TokKind.ident, 'имя параметра').value);
      while (_match(TokKind.comma)) {
        params.add(_expect(TokKind.ident, 'имя параметра').value);
      }
    }
    _expect(TokKind.rparen, ')');
    final body = _parseBlock(stopAt: [TokKind.kwEnd]);
    _expect(TokKind.kwEnd, 'end');
    return FunctionDecl(nameTok.value, params, body, isLocal: isLocal);
  }

  Stmt _parseIf() {
    _advance(); // if
    final cond = _parseExpr();
    _expect(TokKind.kwThen, 'then');
    final thenBody = _parseBlock(
      stopAt: [TokKind.kwElse, TokKind.kwElseif, TokKind.kwEnd],
    );

    List<Stmt>? elseBody;
    if (_check(TokKind.kwElseif)) {
      elseBody = [_parseElseifAsIf()];
    } else if (_match(TokKind.kwElse)) {
      elseBody = _parseBlock(stopAt: [TokKind.kwEnd]);
      _expect(TokKind.kwEnd, 'end');
    } else {
      _expect(TokKind.kwEnd, 'end');
    }
    return IfStmt(cond, thenBody, elseBody);
  }

  /// elseif сворачиваем в вложенный IfStmt внутри elseBody.
  Stmt _parseElseifAsIf() {
    _advance(); // elseif
    final cond = _parseExpr();
    _expect(TokKind.kwThen, 'then');
    final thenBody = _parseBlock(
      stopAt: [TokKind.kwElse, TokKind.kwElseif, TokKind.kwEnd],
    );

    List<Stmt>? elseBody;
    if (_check(TokKind.kwElseif)) {
      elseBody = [_parseElseifAsIf()];
    } else if (_match(TokKind.kwElse)) {
      elseBody = _parseBlock(stopAt: [TokKind.kwEnd]);
      _expect(TokKind.kwEnd, 'end');
    } else {
      _expect(TokKind.kwEnd, 'end');
    }
    return IfStmt(cond, thenBody, elseBody);
  }

  Stmt _parseFor() {
    _advance(); // for
    final first = _expect(TokKind.ident, 'имя счётчика');
    if (_match(TokKind.assign)) {
      // for i = start, finish [, step] do ... end
      final start = _parseExpr();
      _expect(TokKind.comma, ',');
      final finish = _parseExpr();
      Expr? step;
      if (_match(TokKind.comma)) {
        step = _parseExpr();
      }
      _expect(TokKind.kwDo, 'do');
      final body = _parseBlock(stopAt: [TokKind.kwEnd]);
      _expect(TokKind.kwEnd, 'end');
      return ForNumStmt(first.value, start, finish, step, body);
    }
    // for k [, v] in expr do ... end
    final names = <String>[first.value];
    while (_match(TokKind.comma)) {
      names.add(_expect(TokKind.ident, 'имя').value);
    }
    _expect(TokKind.kwIn, 'in');
    final iterator = _parseExpr();
    _expect(TokKind.kwDo, 'do');
    final body = _parseBlock(stopAt: [TokKind.kwEnd]);
    _expect(TokKind.kwEnd, 'end');
    return ForInStmt(names, iterator, body);
  }

  Stmt _parseDo() {
    _advance(); // do
    final body = _parseBlock(stopAt: [TokKind.kwEnd]);
    _expect(TokKind.kwEnd, 'end');
    return DoStmt(body);
  }

  Stmt _parseReturn() {
    _advance(); // return
    final values = <Expr>[];
    if (!_checkAny([
      TokKind.kwEnd,
      TokKind.kwElse,
      TokKind.kwElseif,
      TokKind.eof,
      TokKind.semi,
    ])) {
      values.add(_parseExpr());
      while (_match(TokKind.comma)) {
        values.add(_parseExpr());
      }
    }
    _match(TokKind.semi);
    return ReturnStmt(values);
  }

  Stmt _parseExprOrAssign() {
    final expr = _parseExpr();
    if (_match(TokKind.assign)) {
      final value = _parseExpr();
      return Assign(expr, value);
    }
    return ExprStmt(expr);
  }

  // ===== Expressions (приоритеты как в Lua) =====

  Expr _parseExpr() => _parseOr();

  Expr _parseOr() {
    var left = _parseAnd();
    while (_check(TokKind.kwOr)) {
      _advance();
      left = BinOp('or', left, _parseAnd());
    }
    return left;
  }

  Expr _parseAnd() {
    var left = _parseCompare();
    while (_check(TokKind.kwAnd)) {
      _advance();
      left = BinOp('and', left, _parseCompare());
    }
    return left;
  }

  Expr _parseCompare() {
    var left = _parseConcat();
    while (_checkAny([
      TokKind.eq,
      TokKind.neq,
      TokKind.lt,
      TokKind.lte,
      TokKind.gt,
      TokKind.gte,
    ])) {
      final op = _advance();
      left = BinOp(op.value, left, _parseConcat());
    }
    return left;
  }

  Expr _parseConcat() {
    final left = _parseAdd();
    if (_check(TokKind.concat)) {
      _advance();
      final right = _parseConcat(); // правоассоциативен
      return BinOp('..', left, right);
    }
    return left;
  }

  Expr _parseAdd() {
    var left = _parseMul();
    while (_checkAny([TokKind.plus, TokKind.minus])) {
      final op = _advance();
      left = BinOp(op.value, left, _parseMul());
    }
    return left;
  }

  Expr _parseMul() {
    var left = _parseUnary();
    while (_checkAny([TokKind.star, TokKind.slash, TokKind.percent])) {
      final op = _advance();
      left = BinOp(op.value, left, _parseUnary());
    }
    return left;
  }

  Expr _parseUnary() {
    if (_check(TokKind.minus)) {
      _advance();
      return UnOp('-', _parseUnary());
    }
    if (_check(TokKind.kwNot)) {
      _advance();
      return UnOp('not', _parseUnary());
    }
    return _parsePow();
  }

  /// ^ правоассоциативен и выше унарных:
  /// -2^2 = -(2^2); 2^-2 = 2^(-2).
  Expr _parsePow() {
    final left = _parsePostfix();
    if (_check(TokKind.caret)) {
      _advance();
      final right = _parseUnary();
      return BinOp('^', left, right);
    }
    return left;
  }

  Expr _parsePostfix() {
    var expr = _parsePrimary();
    while (true) {
      if (_check(TokKind.dot)) {
        _advance();
        final name = _expect(TokKind.ident, 'имя поля');
        expr = FieldAccess(expr, name.value);
      } else if (_check(TokKind.lbracket)) {
        _advance();
        final idx = _parseExpr();
        _expect(TokKind.rbracket, ']');
        expr = Index(expr, idx);
      } else if (_check(TokKind.colon)) {
        _advance();
        final name = _expect(TokKind.ident, 'имя метода');
        final args = _parseCallArgs();
        expr = Call(FieldAccess(expr, name.value), args, isMethod: true);
      } else if (_check(TokKind.lparen)) {
        final args = _parseCallArgs();
        expr = Call(expr, args);
      } else {
        break;
      }
    }
    return expr;
  }

  List<Expr> _parseCallArgs() {
    if (_check(TokKind.lparen)) {
      _advance();
      final args = <Expr>[];
      if (!_check(TokKind.rparen)) {
        args.add(_parseExpr());
        while (_match(TokKind.comma)) {
          args.add(_parseExpr());
        }
      }
      _expect(TokKind.rparen, ')');
      return args;
    }
    if (_check(TokKind.lbrace)) {
      return [_parseTableLit()]; // f{...}
    }
    if (_check(TokKind.string)) {
      return [StrLit(_advance().value)]; // f"str"
    }
    throw LuaParseError('Ожидались аргументы вызова', _cur.line);
  }

  Expr _parsePrimary() {
    final t = _cur;
    switch (t.kind) {
      case TokKind.number:
        _advance();
        return NumLit(double.parse(t.value));
      case TokKind.string:
        _advance();
        return StrLit(t.value);
      case TokKind.kwTrue:
        _advance();
        return BoolLit(true);
      case TokKind.kwFalse:
        _advance();
        return BoolLit(false);
      case TokKind.kwNil:
        _advance();
        return NilLit();
      case TokKind.ident:
        _advance();
        return Ident(t.value);
      case TokKind.lparen:
        _advance();
        final e = _parseExpr();
        _expect(TokKind.rparen, ')');
        return e;
      case TokKind.lbrace:
        return _parseTableLit();
      default:
        throw LuaParseError(
          'Неожиданный токен ${t.kind.name} "${t.value}"',
          t.line,
        );
    }
  }

  Expr _parseTableLit() {
    _expect(TokKind.lbrace, '{');
    final arrayPart = <Expr>[];
    final mapPart = <String, Expr>{};
    while (!_check(TokKind.rbrace)) {
      if (_check(TokKind.ident) && _next?.kind == TokKind.assign) {
        final key = _advance().value;
        _advance(); // =
        mapPart[key] = _parseExpr();
      } else {
        arrayPart.add(_parseExpr());
      }
      if (_check(TokKind.comma) || _check(TokKind.semi)) {
        _advance();
      } else {
        break;
      }
    }
    _expect(TokKind.rbrace, '}');
    return TableLit(arrayPart, mapPart);
  }
}