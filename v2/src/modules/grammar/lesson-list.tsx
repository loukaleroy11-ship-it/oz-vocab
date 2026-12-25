import { Check, ChevronRight } from "lucide-react";
import Link from "next/link";
import { isMastered, type LessonProgress } from "./domain";

export function LessonList({ lessons }: { lessons: LessonProgress[] }) {
  return (
    <ul className="divide-y divide-line rounded-2xl border border-line bg-surface">
      {lessons.map((lesson) => (
        <li key={lesson.slug} className="first:*:rounded-t-2xl last:*:rounded-b-2xl">
          <Link
            href={`/grammar/${lesson.slug}`}
            className="grid min-h-16 grid-cols-[1fr_auto_auto] items-center gap-x-4 px-4 py-3 hover:bg-sunken sm:px-5"
          >
            <span className="min-w-0">
              <span className="block font-semibold">{lesson.title_fr}</span>
              <span lang="en" className="block text-base text-muted">
                {lesson.title_en}
              </span>
            </span>
            <span className="text-right text-base text-muted">
              <Status lesson={lesson} /> <span className="font-semibold">{lesson.cefr_level}</span>
            </span>
            <ChevronRight aria-hidden className="size-5 text-muted" />
          </Link>
        </li>
      ))}
    </ul>
  );
}

function Status({ lesson }: { lesson: LessonProgress }) {
  if (isMastered(lesson)) {
    return (
      <span className="inline-flex items-center gap-1.5 text-ink">
        <Check aria-hidden className="size-4 text-primary" />
        Acquise
      </span>
    );
  }
  if (lesson.attempted === 0) return null;
  return (
    <span className="tabular-nums">
      {lesson.correct} / {lesson.exercises}
      <span className="sr-only"> exercices réussis</span>
    </span>
  );
}
