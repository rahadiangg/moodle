<?php
// Optional functional smoke for DB-engine compatibility (see scripts/README.md).
// Creates a course + student + enrolment + quiz + True/False question via Moodle's
// real APIs, so every write goes through the app's DML layer. Run INSIDE a web/cron
// pod: `php /tmp/setup_test.php`. Idempotent (deletes prior TAURUS101/student1 first).
// After it prints SETUP_OK, log in as student1 / Student#2026 and attempt the quiz;
// the grade should land in mdl_quiz_grades / mdl_grade_grades.
define('CLI_SCRIPT', true);
require('/var/www/html/config.php');
require_once($CFG->dirroot.'/course/lib.php');
require_once($CFG->dirroot.'/lib/enrollib.php');
require_once($CFG->dirroot.'/user/lib.php');
require_once($CFG->dirroot.'/course/modlib.php');
require_once($CFG->dirroot.'/question/engine/lib.php');
require_once($CFG->dirroot.'/question/type/truefalse/questiontype.php');
require_once($CFG->dirroot.'/mod/quiz/locallib.php');
global $DB, $CFG;

// Act as admin so editor draft-file handling / contexts resolve.
\core\session\manager::set_user(get_admin());

mtrace("DB family: ".$DB->get_dbfamily()."  driver: ".get_class($DB));

try {
    // 1. Course (clean slate).
    if ($c = $DB->get_record('course', ['shortname' => 'TAURUS101'])) {
        delete_course($c, false);
        mtrace("Deleted pre-existing course id={$c->id}");
    }
    $course = create_course((object)[
        'fullname'      => 'DB Compatibility Course',
        'shortname'     => 'TAURUS101',
        'category'      => 1,
        'format'        => 'topics',
        'numsections'   => 3,
        'summary'       => 'Course to exercise the database.',
        'summaryformat' => FORMAT_HTML,
    ]);
    mtrace("Created course id={$course->id}");

    // 2. Student.
    if ($u = $DB->get_record('user', ['username' => 'student1'])) {
        delete_user($u);
        mtrace("Deleted pre-existing student id={$u->id}");
    }
    $su = new stdClass();
    $su->auth = 'manual';
    $su->confirmed = 1;
    $su->mnethostid = $CFG->mnet_localhost_id;
    $su->username = 'student1';
    $su->password = 'Student#2026';
    $su->firstname = 'Test';
    $su->lastname = 'Student';
    $su->email = 'student1@example.com';
    $studentid = user_create_user($su, true, false);
    mtrace("Created student id={$studentid}");

    // 3. Enrol as student.
    $manual = enrol_get_plugin('manual');
    $instance = $DB->get_record('enrol', ['courseid' => $course->id, 'enrol' => 'manual'], '*', MUST_EXIST);
    $studentrole = $DB->get_record('role', ['shortname' => 'student'], '*', MUST_EXIST);
    $manual->enrol_user($instance, $studentid, $studentrole->id);
    mtrace("Enrolled student {$studentid} as role {$studentrole->id}");

    // 4. Quiz module (hand-built moduleinfo — supply the defaults the mod_form normally would).
    $module = $DB->get_record('modules', ['name' => 'quiz'], '*', MUST_EXIST);
    $mi = new stdClass();
    $mi->modulename = 'quiz';
    $mi->module = $module->id;
    $mi->course = $course->id;
    $mi->section = 1;
    $mi->visible = 1;
    $mi->name = 'DB Quiz';
    $mi->intro = 'Answer the question below.';
    $mi->introformat = FORMAT_HTML;
    $mi->introeditor = ['text' => 'Answer the question below.', 'format' => FORMAT_HTML, 'itemid' => 0];
    $mi->timeopen = 0; $mi->timeclose = 0; $mi->timelimit = 0;
    $mi->overduehandling = 'autosubmit';
    $mi->graceperiod = 0;
    $mi->preferredbehaviour = 'deferredfeedback';
    $mi->canredoquestions = 0;
    $mi->attempts = 0;
    $mi->attemptonlast = 0;
    $mi->grademethod = 1;            // QUIZ_GRADEHIGHEST
    $mi->decimalpoints = 2;
    $mi->questiondecimalpoints = -1;
    $mi->shuffleanswers = 1;
    $mi->questionsperpage = 1;
    $mi->navmethod = 'free';
    $mi->sumgrades = 0;
    $mi->grade = 100;
    $mi->gradepass = 0;
    $mi->password = '';              // NOT NULL access-password (no mod_form default here)
    $mi->subnet = '';
    $mi->browsersecurity = '-';
    $mi->delay1 = 0; $mi->delay2 = 0;
    $mi->showuserpicture = 0; $mi->showblocks = 0;
    $mi->completionattemptsexhausted = 0; $mi->completionminattempts = 0;
    $allreview = 0x10000 | 0x01000 | 0x00100 | 0x00010 | 0x00001;
    foreach (['reviewattempt','reviewcorrectness','reviewmaxmarks','reviewmarks','reviewspecificfeedback',
              'reviewgeneralfeedback','reviewrightanswer','reviewoverallfeedback'] as $f) {
        $mi->$f = $allreview;
    }
    $mi = add_moduleinfo($mi, $course);
    $quizid = $mi->instance; $cmid = $mi->coursemodule;
    mtrace("Created quiz instance id={$quizid} cmid={$cmid}");

    // 5. True/False question -> quiz.
    $coursecontext = context_course::instance($course->id);
    $qcat = $DB->get_record('question_categories', ['contextid' => $coursecontext->id]);
    if (!$qcat) {
        $qcat = question_make_default_categories([$coursecontext]);
    }
    $qtype = question_bank::get_qtype('truefalse');
    $q = new stdClass();
    $q->category = $qcat->id;
    $q->qtype = 'truefalse';
    $q->createdby = 2; $q->modifiedby = 2;
    $q->context = $coursecontext;
    $q->name = 'DB is compatible';
    $q->questiontext = ['text' => 'This database engine is compatible. True or False?', 'format' => FORMAT_HTML, 'itemid' => 0];
    $q->questiontextformat = FORMAT_HTML;
    $q->generalfeedback = ['text' => '', 'format' => FORMAT_HTML, 'itemid' => 0];
    $q->generalfeedbackformat = FORMAT_HTML;
    $q->defaultmark = 1; $q->penalty = 1;
    $q->correctanswer = 1;           // True is correct
    $q->feedbacktrue = ['text' => 'Correct.', 'format' => FORMAT_HTML, 'itemid' => 0];
    $q->feedbackfalse = ['text' => 'Incorrect.', 'format' => FORMAT_HTML, 'itemid' => 0];
    $newq = new stdClass();
    $newq->category = $qcat->id;
    $newq->qtype = 'truefalse';      // save_question reads qtype from the question object (qtypebase L527)
    $newq = $qtype->save_question($newq, $q);
    mtrace("Created question id={$newq->id}");

    $quiz = $DB->get_record('quiz', ['id' => $quizid], '*', MUST_EXIST);
    quiz_add_quiz_question($newq->id, $quiz, 0);
    quiz_update_sumgrades($quiz);     // recompute sumgrades after adding the question
    mtrace("Added question to quiz; sumgrades recomputed");

    mtrace("SETUP_OK course={$course->id} cmid={$cmid} quiz={$quizid} student={$studentid} question={$newq->id}");
} catch (Throwable $e) {
    mtrace("EXCEPTION: ".get_class($e).": ".$e->getMessage());
    if (!empty($e->debuginfo)) { mtrace("DEBUGINFO: ".$e->debuginfo); }
    exit(1);
}
