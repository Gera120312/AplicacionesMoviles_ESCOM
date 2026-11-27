"""Backend REST de la Práctica 5 (continúa la Práctica 2).

Mejoras respecto a la Práctica 2:
- SECRET_KEY obligatoria por variable de entorno (sin valores por defecto en el código).
- Rol administrador (ADMIN_USERNAMES) validado en el backend.
- Historial de búsquedas y favoritos por usuario.
- Validación de datos de entrada (respuestas 400 en vez de errores 500).
"""

import os
from datetime import datetime, timezone
from functools import wraps

from flask import Flask, jsonify, request
from flask_bcrypt import Bcrypt
from flask_sqlalchemy import SQLAlchemy
from itsdangerous import BadTimeSignature, SignatureExpired, URLSafeTimedSerializer

app = Flask(__name__)
app.config["SQLALCHEMY_DATABASE_URI"] = os.environ.get("DATABASE_URL", "sqlite:///site.db")
app.config["SQLALCHEMY_TRACK_MODIFICATIONS"] = False

SECRET_KEY = os.environ.get("SECRET_KEY")
if not SECRET_KEY:
    raise RuntimeError("Define la variable de entorno SECRET_KEY (no se guardan secretos en el código).")
app.config["SECRET_KEY"] = SECRET_KEY

TOKEN_MAX_AGE = 3600  # segundos
ADMIN_USERNAMES = {u.strip() for u in os.environ.get("ADMIN_USERNAMES", "").split(",") if u.strip()}

db = SQLAlchemy(app)
bcrypt = Bcrypt(app)
serializer = URLSafeTimedSerializer(SECRET_KEY)


def now_iso():
    return datetime.now(timezone.utc).isoformat()


# ---------- Modelos ----------
class User(db.Model):
    id = db.Column(db.Integer, primary_key=True)
    username = db.Column(db.String(20), unique=True, nullable=False)
    password = db.Column(db.String(60), nullable=False)
    is_admin = db.Column(db.Boolean, nullable=False, default=False)
    products = db.relationship("Product", backref="owner", lazy=True)


class Product(db.Model):
    id = db.Column(db.Integer, primary_key=True)
    name = db.Column(db.String(100), nullable=False)
    quantity = db.Column(db.Integer, nullable=False, default=0)
    price = db.Column(db.Float, nullable=False, default=0.0)
    user_id = db.Column(db.Integer, db.ForeignKey("user.id"), nullable=False)


class SearchHistory(db.Model):
    id = db.Column(db.Integer, primary_key=True)
    user_id = db.Column(db.Integer, db.ForeignKey("user.id"), nullable=False)
    term = db.Column(db.String(200), nullable=False)
    searched_at = db.Column(db.String(40), nullable=False)
    __table_args__ = (db.UniqueConstraint("user_id", "term"),)


class Favorite(db.Model):
    id = db.Column(db.Integer, primary_key=True)
    user_id = db.Column(db.Integer, db.ForeignKey("user.id"), nullable=False)
    work_key = db.Column(db.String(120), nullable=False)
    title = db.Column(db.String(300), nullable=False)
    author = db.Column(db.String(300), nullable=False, default="")
    year = db.Column(db.Integer)
    cover_id = db.Column(db.Integer)
    __table_args__ = (db.UniqueConstraint("user_id", "work_key"),)

    def to_json(self):
        return {
            "key": self.work_key,
            "title": self.title,
            "author_name": [a for a in self.author.split(", ") if a],
            "first_publish_year": self.year,
            "cover_i": self.cover_id,
        }


# ---------- Utilidades ----------
def json_body():
    data = request.get_json(silent=True)
    return data if isinstance(data, dict) else None


def bad_request(message):
    return jsonify({"message": message}), 400


def valid_credentials(data):
    user = data.get("username")
    password = data.get("password")
    if not isinstance(user, str) or not (3 <= len(user.strip()) <= 20):
        return "El usuario debe tener entre 3 y 20 caracteres"
    if not isinstance(password, str) or not (6 <= len(password) <= 72):
        return "La contraseña debe tener entre 6 y 72 caracteres"
    return None


def validate_product(data, partial=False):
    clean = {}
    if "name" in data or not partial:
        name = data.get("name")
        if not isinstance(name, str) or not name.strip() or len(name.strip()) > 100:
            return None, "El nombre es obligatorio (máximo 100 caracteres)"
        clean["name"] = name.strip()
    if "quantity" in data or not partial:
        qty = data.get("quantity", 0)
        if isinstance(qty, bool) or not isinstance(qty, int) or qty < 0:
            return None, "La cantidad debe ser un entero mayor o igual a 0"
        clean["quantity"] = qty
    if "price" in data or not partial:
        price = data.get("price", 0.0)
        if isinstance(price, bool) or not isinstance(price, (int, float)) or price < 0:
            return None, "El precio debe ser un número mayor o igual a 0"
        clean["price"] = float(price)
    return clean, None


def optional_int(value):
    return value if isinstance(value, int) and not isinstance(value, bool) else None


# ---------- Autenticación ----------
def token_required(f):
    @wraps(f)
    def decorated(*args, **kwargs):
        parts = request.headers.get("Authorization", "").split(" ")
        if len(parts) != 2 or parts[0] != "Bearer":
            return jsonify({"message": "Falta el token de sesión"}), 401
        try:
            data = serializer.loads(parts[1], max_age=TOKEN_MAX_AGE)
        except SignatureExpired:
            return jsonify({"message": "El token ha expirado"}), 401
        except BadTimeSignature:
            return jsonify({"message": "Token inválido"}), 401
        user = db.session.get(User, data.get("user_id"))
        if user is None:
            return jsonify({"message": "Token inválido"}), 401
        return f(user, *args, **kwargs)

    return decorated


def admin_required(f):
    @wraps(f)
    def decorated(current_user, *args, **kwargs):
        if not current_user.is_admin:
            return jsonify({"message": "Acceso denegado: se requiere rol administrador"}), 403
        return f(current_user, *args, **kwargs)

    return token_required(decorated)


# ---------- Rutas públicas ----------
@app.route("/")
def hello():
    return jsonify({"message": "API de Inventario (Práctica 5) funcionando"})


@app.route("/register", methods=["POST"])
def register():
    data = json_body()
    if data is None:
        return bad_request("JSON inválido")
    error = valid_credentials(data)
    if error:
        return bad_request(error)
    username = data["username"].strip()
    if User.query.filter_by(username=username).first():
        return bad_request("El usuario ya existe")
    hashed = bcrypt.generate_password_hash(data["password"]).decode("utf-8")
    db.session.add(User(username=username, password=hashed, is_admin=username in ADMIN_USERNAMES))
    db.session.commit()
    return jsonify({"message": "Usuario creado exitosamente"}), 201


@app.route("/login", methods=["POST"])
def login():
    data = json_body()
    if data is None:
        return bad_request("JSON inválido")
    username = data.get("username")
    password = data.get("password")
    if not isinstance(username, str) or not isinstance(password, str):
        return jsonify({"status": "error", "message": "Credenciales inválidas"}), 401
    user = User.query.filter_by(username=username.strip()).first()
    if user and bcrypt.check_password_hash(user.password, password):
        token = serializer.dumps({"user_id": user.id})
        return jsonify({
            "status": "success",
            "message": "Login exitoso",
            "token": token,
            "username": user.username,
            "is_admin": user.is_admin,
        }), 200
    return jsonify({"status": "error", "message": "Credenciales inválidas"}), 401


@app.route("/me")
@token_required
def me(user):
    return jsonify({"username": user.username, "is_admin": user.is_admin}), 200


# ---------- Inventario (CRUD) ----------
@app.route("/products", methods=["GET"])
@token_required
def get_products(user):
    products = Product.query.filter_by(user_id=user.id).order_by(Product.id).all()
    return jsonify({"products": [
        {"id": p.id, "name": p.name, "quantity": p.quantity, "price": p.price} for p in products
    ]}), 200


@app.route("/products", methods=["POST"])
@token_required
def create_product(user):
    data = json_body()
    if data is None:
        return bad_request("JSON inválido")
    clean, error = validate_product(data)
    if error:
        return bad_request(error)
    product = Product(user_id=user.id, **clean)
    db.session.add(product)
    db.session.commit()
    return jsonify({"message": "Producto creado", "product_id": product.id}), 201


@app.route("/products/<int:product_id>", methods=["PUT"])
@token_required
def update_product(user, product_id):
    product = Product.query.filter_by(id=product_id, user_id=user.id).first()
    if product is None:
        return jsonify({"message": "Producto no encontrado o sin permisos"}), 404
    data = json_body()
    if data is None:
        return bad_request("JSON inválido")
    clean, error = validate_product(data, partial=True)
    if error:
        return bad_request(error)
    for field, value in clean.items():
        setattr(product, field, value)
    db.session.commit()
    return jsonify({"message": "Producto actualizado"}), 200


@app.route("/products/<int:product_id>", methods=["DELETE"])
@token_required
def delete_product(user, product_id):
    product = Product.query.filter_by(id=product_id, user_id=user.id).first()
    if product is None:
        return jsonify({"message": "Producto no encontrado o sin permisos"}), 404
    db.session.delete(product)
    db.session.commit()
    return jsonify({"message": "Producto eliminado"}), 200


# ---------- Historial de búsquedas (por usuario) ----------
@app.route("/history", methods=["GET"])
@token_required
def get_history(user):
    rows = (SearchHistory.query.filter_by(user_id=user.id)
            .order_by(SearchHistory.searched_at.desc()).limit(20).all())
    return jsonify({"history": [{"query": r.term, "searched_at": r.searched_at} for r in rows]}), 200


@app.route("/history", methods=["POST"])
@token_required
def add_history(user):
    data = json_body()
    if data is None:
        return bad_request("JSON inválido")
    term = data.get("query")
    if not isinstance(term, str) or not term.strip() or len(term.strip()) > 200:
        return bad_request("La búsqueda debe tener entre 1 y 200 caracteres")
    term = term.strip()
    row = SearchHistory.query.filter_by(user_id=user.id, term=term).first()
    if row:
        row.searched_at = now_iso()
    else:
        db.session.add(SearchHistory(user_id=user.id, term=term, searched_at=now_iso()))
    db.session.commit()
    return jsonify({"message": "Búsqueda registrada"}), 200


@app.route("/history", methods=["DELETE"])
@token_required
def clear_history(user):
    SearchHistory.query.filter_by(user_id=user.id).delete()
    db.session.commit()
    return jsonify({"message": "Historial eliminado"}), 200


# ---------- Favoritos (por usuario, idempotentes) ----------
@app.route("/favorites", methods=["GET"])
@token_required
def get_favorites(user):
    rows = Favorite.query.filter_by(user_id=user.id).order_by(Favorite.title).all()
    return jsonify({"favorites": [f.to_json() for f in rows]}), 200


@app.route("/favorites", methods=["POST"])
@token_required
def add_favorite(user):
    data = json_body()
    if data is None:
        return bad_request("JSON inválido")
    key = data.get("work_key")
    title = data.get("title")
    if not isinstance(key, str) or not key.strip() or len(key.strip()) > 120:
        return bad_request("work_key es obligatorio (máximo 120 caracteres)")
    if not isinstance(title, str) or not title.strip() or len(title.strip()) > 300:
        return bad_request("title es obligatorio (máximo 300 caracteres)")
    key = key.strip()
    if Favorite.query.filter_by(user_id=user.id, work_key=key).first():
        return jsonify({"message": "Ya estaba en favoritos"}), 200
    author = data.get("author") if isinstance(data.get("author"), str) else ""
    db.session.add(Favorite(
        user_id=user.id,
        work_key=key,
        title=title.strip(),
        author=author[:300],
        year=optional_int(data.get("year")),
        cover_id=optional_int(data.get("cover_id")),
    ))
    db.session.commit()
    return jsonify({"message": "Favorito guardado"}), 201


@app.route("/favorites", methods=["DELETE"])
@token_required
def delete_favorite(user):
    key = request.args.get("work_key", "").strip()
    if not key:
        return bad_request("Falta el parámetro work_key")
    Favorite.query.filter_by(user_id=user.id, work_key=key).delete()
    db.session.commit()
    return jsonify({"message": "Favorito eliminado (si existía)"}), 200


# ---------- Administración (validada en el backend) ----------
@app.route("/admin/users", methods=["GET"])
@admin_required
def admin_list_users(admin):
    users = User.query.order_by(User.username).all()
    return jsonify({"users": [
        {"id": u.id, "username": u.username, "is_admin": u.is_admin} for u in users
    ]}), 200


@app.route("/admin/users/<int:uid>/history", methods=["GET"])
@admin_required
def admin_user_history(admin, uid):
    target = db.session.get(User, uid)
    if target is None:
        return jsonify({"message": "Usuario no encontrado"}), 404
    rows = (SearchHistory.query.filter_by(user_id=uid)
            .order_by(SearchHistory.searched_at.desc()).all())
    return jsonify({
        "username": target.username,
        "history": [{"query": r.term, "searched_at": r.searched_at} for r in rows],
    }), 200


@app.route("/admin/users/<int:uid>/favorites", methods=["GET"])
@admin_required
def admin_user_favorites(admin, uid):
    target = db.session.get(User, uid)
    if target is None:
        return jsonify({"message": "Usuario no encontrado"}), 404
    rows = Favorite.query.filter_by(user_id=uid).order_by(Favorite.title).all()
    return jsonify({
        "username": target.username,
        "favorites": [f.to_json() for f in rows],
    }), 200


if __name__ == "__main__":
    with app.app_context():
        db.create_all()
    app.run(host="0.0.0.0", port=5000, debug=False)
