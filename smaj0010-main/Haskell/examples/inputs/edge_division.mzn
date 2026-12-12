var -10..10: x;
var -10..10: y;
var -10..10: z;

constraint x = -7 / 3;
constraint y = 7 / 3;
constraint z = -(7 / 3);

solve satisfy;
