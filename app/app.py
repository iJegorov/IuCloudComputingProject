from datetime import datetime
import os
from flask import Flask, redirect, render_template, request, url_for
from flask_sqlalchemy import SQLAlchemy


app = Flask(__name__)
app.config["SQLALCHEMY_DATABASE_URI"] = os.getenv("DATABASE_URL")
# app.config["SQLALCHEMY_DATABASE_URI"] = f"mysql+pymysql://root:{password}@localhost:3306/alchemydb"
db = SQLAlchemy(app)


class Task(db.Model):
    __tablename__ = 'tasks'
    id = db.Column(db.Integer, primary_key = True)
    content = db.Column(db.String(500))
    date_created = db.Column(db.DateTime, default=datetime.utcnow)

    # define how object should look when printed
    def __repr__(self):
        return f"Task {self.id}"


@app.route('/', methods=['POST', 'GET']) # by default only get
def index():
    if request.method == 'POST':
        task_content = request.form['content']
        new_task = Task(content = task_content)

        try:
            db.session.add(new_task)
            db.session.commit()
            return redirect('/')
        except:
            return "Error adding the task..."
        
    else:
        tasks = Task.query.order_by(Task.date_created).all()
        return render_template("index.html", tasks = tasks)
    

@app.route('/delete/<int:id>')
def delete_task(id):
    task_to_delete = Task.query.get_or_404(id)

    try:
        db.session.delete(task_to_delete)
        db.session.commit()
        return redirect('/')
    except:
        return 'Error with deleting the task...'


@app.route('/update/<int:id>', methods=['GET', 'POST'])
def update(id):
    task = Task.query.get_or_404(id)
    
    if request.method == 'POST':
        task.content = request.form['content']
        db.session.commit()
        return redirect(url_for('index'))
    
    return render_template('update.html', task=task)


with app.app_context():
    db.create_all()


# For DEV
# if __name__ == "__main__":
#     app.run(debug=True)

# with app.app_context():
#     db.create_all()


