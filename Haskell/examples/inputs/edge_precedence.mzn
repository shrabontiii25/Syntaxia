var 0..1000: x;
var -100..100: y;
var 0..10: z;
var 0..20: w;

constraint x = 2^3^2;
constraint y = -2^2;
constraint z = 10 - 3 - 2;
constraint w = 100 / 5 / 2;

solve satisfy;
