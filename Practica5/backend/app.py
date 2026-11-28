"""Backend REST de la Práctica 5 (continúa la Práctica 2).

Mejoras respecto a la Práctica 2:
- SECRET_KEY obligatoria por variable de entorno (sin valores por defecto en el código).
- Rol administrador (ADMIN_USERNAMES) validado en el backend.
- Historial de búsquedas y favoritos por usuario.
- Validación de datos de entrada (respuestas 400 en vez de errores 500).
- Inicio de sesión con Google: el backend valida el id_token (firma, audiencia y emisor).
- Clave de idempotencia en POST /products para que los reintentos no dupliquen productos.
"""

import os
import re
import secrets
from datetime import datetime, timedelta, timezone
from functools import wraps

from flask import Flask, jsonify, request
from flask_bcrypt import Bcrypt
from flask_sqlalchemy import SQLAlchemy
from itsdangerous import BadSignature, SignatureExpired, URLSafeTimedSerializer
from sqlalchemy import inspect, text

app = Flask(__name__)
app.config["SQLALCHEMY_DATABASE_URI"] = os.environ.get("DATABASE_URL", "sqlite:///site.db")
app.config["SQLALCHEMY_TRACK_MODIFICATIONS"] = False

SECRET_KEY = os.environ.get("SECRET_KEY")
if not SECRET_KEY:
    raise RuntimeError("Define la variable de entorno SECRET_KEY (no se guardan secretos en el código).")
app.config["SECRET_KEY"] = SECRET_KEY

# Vigencia del token de sesión (por defecto 7 días) para poder restaurar la sesión al reabrir la app.
TOKEN_MAX_AGE = int(os.environ.get("TOKEN_MAX_AGE", str(7 * 24 * 3600)))


def env_set(name, lower=False):
    values = {v.strip() for v in os.environ.get(name, "").split(",") if v.strip()}
    return {v.lower() for v in values} if lower else values


ADMIN_USERNAMES = env_set("ADMIN_USERNAMES")
ADMIN_EMAILS = env_set("ADMIN_EMAILS", lower=True)
# IDs de cliente OAuth aceptados como audiencia del id_token de Google (el cliente "Web" que la app
# usa como serverClientId). Son identificadores públicos, no secretos, pero se configuran por entorno.
GOOGLE_CLIENT_IDS = sorted(env_set("GOOGLE_CLIENT_IDS"))
GOOGLE_ISSUERS = {"accounts.google.com", "https://accounts.google.com"}

db = SQLAlchemy(app)
bcrypt = Bcrypt(app)
serializer = URLSafeTimedSerializer(SECRET_KEY)


def now_iso():
    return datetime.now(timezone.utc).isoformat()


def client_time(value):
    """Acepta la hora ISO 8601 enviada por el cliente (en UTC) si es razonable.

    Se usa para ordenar el historial por la hora real de la búsqueda aunque se haya hecho
    sin conexión. Si falta, es inválida, está en el futuro (>5 min) o tiene más de 30 días,
    se usa la hora del servidor.
    """
    now = datetime.now(timezone.utc)
    if isinstance(value, str):
        try:
            parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
        except ValueError:
            return now.isoformat()
        if parsed.tzinfo is not None:
            parsed = parsed.astimezone(timezone.utc)
            if now - timedelta(days=30) <= parsed <= now + timedelta(minutes=5):
                return parsed.isoformat()
    return now.isoformat()


# ---------- Modelos ----------
class User(db.Model):
    id = db.Column(db.Integer, primary_key=True)
    username = db.Column(db.String(20), unique=True, nullable=False)
    password = db.Column(db.String(60), nullable=False)
    is_admin = db.Column(db.Boolean, nullable=False, default=False)
    # Cuentas de Google: "sub" es el identificador estable del usuario en Google.
    google_sub = db.Column(db.String(64), unique=True)
    email = db.Column(db.String(254))
    products = db.relationship("Product", backref="owner", lazy=True)


class Product(db.Model):
    id = db.Column(db.Integer, primary_key=True)
    name = db.Column(db.String(100), nullable=False)
    quantity = db.Column(db.Integer, nullable=False, default=0)
    price = db.Column(db.Float, nullable=False, default=0.0)
    user_id = db.Column(db.Integer, db.ForeignKey("user.id"), nullable=False)


class IdempotencyKey(db.Model):
    """Recuerda qué producto creó cada clave para responder igual ante un reintento."""
    id = db.Column(db.Integer, primary_key=True)
    user_id = db.Column(db.Integer, db.ForeignKey("user.id"), nullable=False)
    key = db.Column(db.String(80), nullable=False)
    product_id = db.Column(db.Integer, nullable=False)
    __table_args__ = (db.UniqueConstraint("user_id", "key"),)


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
        except BadSignature:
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
        return session_response(user, "Login exitoso")
    return jsonify({"status": "error", "message": "Credenciales inválidas"}), 401


def session_response(user, message):
    token = serializer.dumps({"user_id": user.id})
    return jsonify({
        "status": "success",
        "message": message,
        "token": token,
        "username": user.username,
        "is_admin": user.is_admin,
    }), 200


def verify_google_id_token(raw_token):
    """Valida firma, expiración, audiencia y emisor del id_token con las llaves públicas de Google.

    Devuelve los claims o lanza ValueError. Está aislada para poder sustituirla en las pruebas.
    """
    from google.auth.transport import requests as google_requests
    from google.oauth2 import id_token

    claims = id_token.verify_oauth2_token(
        raw_token, google_requests.Request(), audience=GOOGLE_CLIENT_IDS
    )
    if claims.get("iss") not in GOOGLE_ISSUERS:
        raise ValueError("Emisor no válido")
    return claims


def unique_username_from(email, sub):
    base = re.sub(r"[^a-zA-Z0-9_.-]", "", (email or "").split("@")[0])[:16] or f"g{sub[-8:]}"
    if len(base) < 3:
        base = f"{base}_g"
    candidate, n = base, 1
    while User.query.filter_by(username=candidate).first():
        suffix = str(n)
        candidate = f"{base[:20 - len(suffix)]}{suffix}"
        n += 1
    return candidate


@app.route("/auth/google", methods=["POST"])
def google_login():
    if not GOOGLE_CLIENT_IDS:
        return jsonify({"message": "Inicio de sesión con Google no configurado en el servidor"}), 503
    data = json_body()
    raw = data.get("id_token") if data else None
    if not isinstance(raw, str) or not raw:
        return bad_request("Falta id_token")
    try:
        claims = verify_google_id_token(raw)
    except ValueError:
        return jsonify({"message": "Token de Google inválido"}), 401
    except Exception:  # Sin acceso a las llaves públicas de Google.
        return jsonify({"message": "No se pudo validar con Google; intenta más tarde"}), 503

    sub = claims.get("sub")
    email = (claims.get("email") or "").lower()
    if not isinstance(sub, str) or not sub:
        return jsonify({"message": "Token de Google inválido"}), 401
    if email and claims.get("email_verified") is not True:
        return jsonify({"message": "El correo de Google no está verificado"}), 401

    user = User.query.filter_by(google_sub=sub).first()
    created = user is None
    if created:
        user = User(
            username=unique_username_from(email, sub),
            # Contraseña aleatoria inutilizable: la cuenta solo entra con Google.
            password=bcrypt.generate_password_hash(secrets.token_urlsafe(32)).decode("utf-8"),
            google_sub=sub,
            email=email or None,
            is_admin=bool(email) and email in ADMIN_EMAILS,
        )
        db.session.add(user)
    else:
        user.email = email or user.email
        if email and email in ADMIN_EMAILS:
            user.is_admin = True
    db.session.commit()
    return session_response(user, "Cuenta de Google creada" if created else "Login con Google exitoso")


@app.route("/me")
@token_required
def me(user):
    return jsonify({
        "username": user.username,
        "is_admin": user.is_admin,
        "provider": "google" if user.google_sub else "password",
    }), 200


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

    # Reintentos sin duplicados: la misma clave devuelve el producto ya creado.
    key = request.headers.get("Idempotency-Key", "").strip()[:80]
    if key:
        previous = IdempotencyKey.query.filter_by(user_id=user.id, key=key).first()
        if previous:
            return jsonify({
                "message": "Producto ya creado (reintento)",
                "product_id": previous.product_id,
            }), 200

    product = Product(user_id=user.id, **clean)
    db.session.add(product)
    db.session.flush()
    if key:
        db.session.add(IdempotencyKey(user_id=user.id, key=key, product_id=product.id))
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
    # Hora real de la búsqueda (puede haberse hecho sin conexión y llegar después).
    at = client_time(data.get("searched_at"))
    row = SearchHistory.query.filter_by(user_id=user.id, term=term).first()
    if row:
        # Un reenvío atrasado no debe "envejecer" una búsqueda más reciente.
        if at > row.searched_at:
            row.searched_at = at
    else:
        db.session.add(SearchHistory(user_id=user.id, term=term, searched_at=at))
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
        {
            "id": u.id,
            "username": u.username,
            "is_admin": u.is_admin,
            "provider": "google" if u.google_sub else "password",
        }
        for u in users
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


def init_db():
    """Crea las tablas y agrega columnas nuevas a una base existente (migración ligera)."""
    db.create_all()
    columns = {c["name"] for c in inspect(db.engine).get_columns("user")}
    with db.engine.begin() as conn:
        if "google_sub" not in columns:
            conn.execute(text('ALTER TABLE "user" ADD COLUMN google_sub VARCHAR(64)'))
        if "email" not in columns:
            conn.execute(text('ALTER TABLE "user" ADD COLUMN email VARCHAR(254)'))
        conn.execute(text(
            'CREATE UNIQUE INDEX IF NOT EXISTS ix_user_google_sub ON "user" (google_sub)'
        ))


with app.app_context():
    init_db()


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000, debug=False)
