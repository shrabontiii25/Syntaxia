int: n = 3;
array[1..n] of var 1..3: q;

constraint all(i in 1..n)(q[i + 1] > 0);

solve satisfy;
