-- 16_shift_overlaps.sql: staff shifts + overlap check (a rule constraints can't enforce)
DROP TABLE IF EXISTS public.staff_shifts;

CREATE TABLE public.staff_shifts (
    shift_id    INTEGER GENERATED ALWAYS AS IDENTITY,
    staff_id    INTEGER NOT NULL,
    shift_date  DATE    NOT NULL,
    start_time  TIME    NOT NULL,
    end_time    TIME    NOT NULL,
    CONSTRAINT pk_staff_shifts PRIMARY KEY (shift_id),
    CONSTRAINT chk_staff_shifts_times CHECK (end_time > start_time)
);

INSERT INTO public.staff_shifts (staff_id, shift_date, start_time, end_time)
 VALUES
    (101, '2025-03-10', '08:00', '14:00'),
    (101, '2025-03-10', '13:00', '18:00'),
    (102, '2025-03-10', '06:00', '12:00'),
    (102, '2025-03-10', '12:00', '18:00'),
    (101, '2025-03-11', '08:00', '14:00'),
    (103, '2025-03-10', '08:00', '14:00');

-- Overlap check (pass = only the real clashes come back)
SELECT a.staff_id,
    a.shift_date,
    a.shift_id AS shift_a,
    b.shift_id AS shift_b
FROM staff_shifts a
JOIN staff_shifts b
    ON a.staff_id = b.staff_id
    AND a.shift_date = b.shift_date
    AND a.shift_id < b.shift_id
    AND a.start_time < b.end_time
    AND b.start_time < a.end_time;
-- Result: 1 row. staff_id 101 on 2025-03-10, shifts 1 and 2 (08:00-14:00 vs 13:00-18:00).
-- Staff 102's back-to-back shifts (12:00 end, 12:00 start) are correctly not flagged,
-- because 12:00 < 12:00 is false.
