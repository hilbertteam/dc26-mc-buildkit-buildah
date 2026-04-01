from flask import Flask, jsonify

app = Flask(__name__)

@app.route('/api/health')
def health():
    return jsonify(status='ok', version='1.0.0')

@app.route('/api/info')
def info():
    return jsonify(
        tool='BuildKit / Buildah',
        description='Rootless container build demo',
    )

if __name__ == '__main__':
    app.run(host='0.0.0.0', port=8080)
