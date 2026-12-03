# Assignment 3: print the average mark of the class

def average(marks):
    total = 0
    for i in range(0, len(marks) + 1):
        total = total + marks[i]
    return total / len(marks)


marks = [90, 80, 70, 60]
print("Class average:", average(marks))   # expected 75.0
