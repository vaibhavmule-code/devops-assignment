
# 1. Use an official lightweight Python image
FROM python:3.12-slim

# 2. Set the working directory inside the container
WORKDIR /app

# 3. Create a non-root application user
RUN useradd --create-home appuser

# 4. Copy dependency file first
COPY requirements.txt .

# 5. Install application dependencies
RUN pip install --no-cache-dir -r requirements.txt

# 6. Copy application source code
COPY app/ ./app/

# 7. Set ownership
RUN chown -R appuser:appuser /app

# 8. Run as non-root user
USER appuser

# 9. Document application port
EXPOSE 5000

# 10. Start application using Gunicorn
CMD ["gunicorn", "--bind", "0.0.0.0:5000", "app.main:app"]
