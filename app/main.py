
import os
from flask import Flask, jsonify

app = Flask(__name__)

# Read application name from environment variable
APP_NAME = os.getenv(
    "APP_NAME",
    "DevOps Assignment Application"
)

# Home endpoint
@app.route("/", methods=["GET"])
def home():
    return jsonify({
        "message": f"Welcome to {APP_NAME}"
    }), 200


# Health check endpoint
@app.route("/health", methods=["GET"])
def health():
    return jsonify({
        "status": "healthy"
    }), 200


# Start application
if __name__ == "__main__":
    app.run(
        host="0.0.0.0",
        port=5000
    )
