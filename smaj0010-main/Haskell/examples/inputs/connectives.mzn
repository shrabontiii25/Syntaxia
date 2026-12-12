var 1..5: x;
var 1..5: y;

constraint x > 1 /\ y > x \/ x = 5;
constraint not (x = 2) -> y = 4;

solve satisfy;
