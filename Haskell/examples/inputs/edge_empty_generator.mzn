var 1..3: x;

constraint all(i in 5..1)(x > 100);
constraint x = 2;

solve satisfy;
