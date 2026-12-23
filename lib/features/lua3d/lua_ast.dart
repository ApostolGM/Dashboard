/// Узлы AST. Простая иерархия, без Visitor-паттерна.
abstract class Stmt {}

class LocalAssign extends Stmt {
  final List<String> names;
  final List<Expr> values;
  LocalAssign(this.names, this.values);
}

class Assign extends Stmt {
  final Expr target; // FieldAccess или Index или Ident
  final Expr value;
  Assign(this.target, this.value);
}

class ExprStmt extends Stmt {
  final Expr expr; // обычно вызов
  ExprStmt(this.expr);
}

class ReturnStmt extends Stmt {
  final List<Expr> values;
  ReturnStmt(this.values);
}

class FunctionDecl extends Stmt {
  final String name;
  final List<String> params;
  final List<Stmt> body;
  final bool isLocal;
  FunctionDecl(this.name, this.params, this.body, {this.isLocal = false});
}

class IfStmt extends Stmt {
  final Expr cond;
  final List<Stmt> thenBody;
  final List<Stmt>? elseBody;
  IfStmt(this.cond, this.thenBody, [this.elseBody]);
}

class ForNumStmt extends Stmt {
  final String varName;
  final Expr start;
  final Expr finish;
  final Expr? step;
  final List<Stmt> body;
  ForNumStmt(this.varName, this.start, this.finish, this.step, this.body);
}

class ForInStmt extends Stmt {
  final List<String> names;
  final Expr iterator;
  final List<Stmt> body;
  ForInStmt(this.names, this.iterator, this.body);
}

// ===== Expressions =====

abstract class Expr {}

class NumLit extends Expr {
  final double value;
  NumLit(this.value);
}

class StrLit extends Expr {
  final String value;
  StrLit(this.value);
}

class BoolLit extends Expr {
  final bool value;
  BoolLit(this.value);
}

class NilLit extends Expr {}

class Ident extends Expr {
  final String name;
  Ident(this.name);
}

class BinOp extends Expr {
  final String op; // + - * / % ^ .. == ~= < <= > >= and or
  final Expr left, right;
  BinOp(this.op, this.left, this.right);
}

class UnOp extends Expr {
  final String op; // - not
  final Expr operand;
  UnOp(this.op, this.operand);
}

class Call extends Expr {
  final Expr callee;
  final List<Expr> args;
  final bool isMethod; // если callee это FieldAccess и было двоеточие
  Call(this.callee, this.args, {this.isMethod = false});
}

class FieldAccess extends Expr {
  final Expr object;
  final String field;
  FieldAccess(this.object, this.field);
}

class Index extends Expr {
  final Expr object, index;
  Index(this.object, this.index);
}

class TableLit extends Expr {
  final List<Expr> arrayPart;
  final Map<String, Expr> mapPart;
  TableLit(this.arrayPart, this.mapPart);
}

class DoStmt extends Stmt {
  final List<Stmt> body;
  DoStmt(this.body);
}