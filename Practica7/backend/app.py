"""Backend REST de la Práctica 7 (continúa la Práctica 5).

Reutilizado de la Práctica 5: inventario (CRUD con idempotencia), historial de búsquedas,
favoritos y consultas de administración.

Nuevo en la Práctica 7:
- La identidad la da Firebase Authentication: cada petición trae el ID token de Firebase y se
  verifica con el Admin SDK (firma, expiración, proyecto y revocación). El usuario se identifica
  por su UID validado.
- El rol administrador es el custom claim `admin`, asignado sólo con `manage.py` (Admin SDK).
  El cliente no puede cambiarlo y no existe contraseña maestra.
- Registro de dispositivos (tokens FCM) por cuenta y envío de notificaciones con historial,
  resultados por destinatario y reintentos sin duplicados (`notifications.py`).
"""

import os
from datetime import datetime, timedelta, timezone
from functools import wraps

from flask import Flask, g, jsonify, request
from flask_sqlalchemy import SQLAlchemy

import firebase_service
import notifications

app = Flask(__name__)
app.config["SQLALCHEMY_DATABASE_URI"] = os.environ.get("DATABASE_URL", "sqlite:///site.db")
app.config["SQLALCHEMY_TRACK_MODIFICATIONS"] = False

db = SQLAlchemy(app)


def now_iso():
    return datetime.now(timezone.utc).isoformat()


def client_time(value):
    """Acepta la hora ISO 8601 enviada por el cliente (en UTC) si es razonable (Práctica 5)."""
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
    """Usuario local del inventario. Su identidad es el UID de Firebase (ya no hay contraseñas)."""
    id = db.Column(db.Integer, primary_key=True)
    firebase_uid = db.Column(db.String(128), unique=True, nullable=False)
    username = db.Column(db.String(80), nullable=False)
    products = db.relationship("Product", backref="owner", lazy=True)


class Product(db.Model):
    id = db.Column(db.Integer, primary_key=True)
    name = db.Column(db.String(100), nullable=False)
    quantity = db.Column(db.Integer, nullable=False, default=0)
    price = db.Column(db.Float, nullable=False, default=0.0)
    user_id = db.Column(db.Integer, db.ForeignKey("user.id"), nullable=False)


class IdempotencyKey(db.Model):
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


# ---------- Autenticación (Firebase) ----------
def servicios():
    """Almacén y emisor de notificaciones. Las pruebas los sustituyen por dobles."""
    if "NOTIF_STORE" not in app.config:
        app.config["NOTIF_STORE"] = firebase_service.AlmacenFirestore()
    if "NOTIF_SENDER" not in app.config:
        if os.environ.get("FCM_MODE", "real") == "fake":
            app.config["NOTIF_SENDER"] = notifications.EmisorFalso()
        else:
            app.config["NOTIF_SENDER"] = firebase_service.EmisorFcm()
    return app.config["NOTIF_STORE"], app.config["NOTIF_SENDER"]


def verify_token(raw):
    """Aislada para sustituirla en las pruebas."""
    return firebase_service.verificar_token(raw)


def token_required(f):
    @wraps(f)
    def decorated(*args, **kwargs):
        parts = request.headers.get("Authorization", "").split(" ")
        if len(parts) != 2 or parts[0] != "Bearer" or not parts[1]:
            return jsonify({"message": "Falta el token de sesión"}), 401
        try:
            claims = verify_token(parts[1])
        except ValueError as e:
            return jsonify({"message": str(e)}), 401
        except Exception:  # Sin acceso a Firebase para validar.
            return jsonify({"message": "No se pudo validar la sesión; intenta más tarde"}), 503
        uid = claims.get("uid") or claims.get("sub")
        if not isinstance(uid, str) or not uid:
            return jsonify({"message": "Token inválido"}), 401
        g.claims = claims
        user = User.query.filter_by(firebase_uid=uid).first()
        if user is None:
            name = claims.get("name") or claims.get("email") or uid
            user = User(firebase_uid=uid, username=str(name)[:80])
            db.session.add(user)
            db.session.commit()
        return f(user, *args, **kwargs)

    return decorated


def is_admin():
    return g.get("claims", {}).get("admin") is True


def admin_required(f):
    @wraps(f)
    def decorated(current_user, *args, **kwargs):
        # El rol sale del token verificado, nunca de un dato enviado por el cliente.
        if not is_admin():
            return jsonify({"message": "Acceso denegado: se requiere rol administrador"}), 403
        return f(current_user, *args, **kwargs)

    return token_required(decorated)


# ---------- Rutas públicas ----------
@app.route("/")
def hello():
    return jsonify({"message": "API de Inventario (Práctica 7) funcionando"})


@app.route("/me")
@token_required
def me(user):
    return jsonify({"uid": user.firebase_uid, "username": user.username, "is_admin": is_admin()}), 200


# ---------- Inventario (CRUD, Práctica 5) ----------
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
    key = request.headers.get("Idempotency-Key", "").strip()[:80]
    if key:
        previous = IdempotencyKey.query.filter_by(user_id=user.id, key=key).first()
        if previous:
            return jsonify({"message": "Producto ya creado (reintento)",
                            "product_id": previous.product_id}), 200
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


# ---------- Historial de búsquedas (Práctica 5) ----------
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
    at = client_time(data.get("searched_at"))
    row = SearchHistory.query.filter_by(user_id=user.id, term=term).first()
    if row:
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


# ---------- Favoritos (Práctica 5) ----------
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


# ---------- Dispositivos (tokens FCM por cuenta, Práctica 7) ----------
PLATAFORMAS = ("android", "ios")


@app.route("/devices", methods=["POST"])
@token_required
def register_device(user):
    data = json_body()
    token = data.get("token") if data else None
    platform = data.get("platform") if data else None
    if not isinstance(token, str) or not (20 <= len(token) <= 4096):
        return bad_request("token inválido")
    if platform not in PLATAFORMAS:
        return bad_request("platform debe ser android o ios")
    store, _ = servicios()
    did = store.registrar_dispositivo(user.firebase_uid, token, platform, now_iso())
    return jsonify({"message": "Dispositivo registrado", "id": did}), 200


@app.route("/devices", methods=["DELETE"])
@token_required
def unregister_device(user):
    data = json_body()
    token = data.get("token") if data else None
    if not isinstance(token, str) or not token:
        return bad_request("token inválido")
    store, _ = servicios()
    removed = store.quitar_dispositivo(user.firebase_uid, token)
    return jsonify({"message": "Dispositivo eliminado" if removed else "No estaba registrado"}), 200


@app.route("/devices", methods=["GET"])
@token_required
def list_devices(user):
    store, _ = servicios()
    items = [{"id": d["id"], "platform": d.get("platform"), "updatedAt": d.get("updatedAt")}
             for d in store.dispositivos_de(user.firebase_uid)]
    return jsonify({"devices": items}), 200


# ---------- Notificaciones (sólo administradores, Práctica 7) ----------
@app.route("/admin/recipients", methods=["GET"])
@admin_required
def admin_recipients(admin):
    """Sólo lo necesario para elegir destinatarios: UID, nombre visible y número de dispositivos."""
    store, _ = servicios()
    return jsonify({"recipients": store.resumen_destinatarios()}), 200


@app.route("/admin/notifications", methods=["POST"])
@admin_required
def admin_send(admin):
    store, sender = servicios()
    try:
        result = notifications.procesar_envio(store, sender, admin.firebase_uid, json_body(), now_iso())
    except notifications.ErrorEnvio as e:
        return jsonify({"message": e.mensaje}), e.status
    return jsonify(result), 200 if result["reintento"] else 201


@app.route("/admin/notifications/<nid>", methods=["GET"])
@admin_required
def admin_notification(admin, nid):
    store, _ = servicios()
    doc = store.obtener_notificacion(nid)
    if doc is None:
        return jsonify({"message": "Notificación no encontrada"}), 404
    deliveries = [{"uid": uid, **(store.obtener_entrega(nid, uid) or {"status": "pendiente"})}
                  for uid in doc.get("recipients", [])]
    doc.pop("hash", None)
    return jsonify({"id": nid, **doc, "deliveries": deliveries}), 200


# ---------- Administración heredada de la Práctica 5 ----------
@app.route("/admin/users", methods=["GET"])
@admin_required
def admin_list_users(admin):
    users = User.query.order_by(User.username).all()
    return jsonify({"users": [{"id": u.id, "username": u.username} for u in users]}), 200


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
    return jsonify({"username": target.username, "favorites": [f.to_json() for f in rows]}), 200


with app.app_context():
    db.create_all()


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000, debug=False)
