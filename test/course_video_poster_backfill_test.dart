import 'package:controle_total_premium/services/course_video_poster_backfill.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const mp4 = 'https://firebasestorage.googleapis.com/v0/b/x/o/v.mp4';
  const jpg = 'https://firebasestorage.googleapis.com/v0/b/x/o/poster.jpg';

  test('curso com MP4 sem quadro gravado precisa de capa', () {
    expect(
      CourseVideoPosterBackfill.precisa({
        'mp4Urls': [
          {'url': mp4},
        ],
      }),
      isTrue,
    );
    expect(CourseVideoPosterBackfill.precisa({'mp4Url': mp4}), isTrue);
  });

  test('aula sem quadro ainda precisa, mesmo com a capa do curso', () {
    expect(
      CourseVideoPosterBackfill.precisa({
        'videoPosterUrl': jpg,
        'mp4Urls': [
          {'url': mp4, 'posterUrl': jpg},
          {'url': '$mp4?2'},
        ],
      }),
      isTrue,
    );
  });

  test('tudo gravado, YouTube ou sem vídeo: nada a fazer', () {
    expect(
      CourseVideoPosterBackfill.precisa({
        'videoPosterUrl': jpg,
        'mp4Urls': [
          {'url': mp4, 'posterUrl': jpg},
        ],
      }),
      isFalse,
    );
    expect(
      CourseVideoPosterBackfill.precisa(
          {'youtubeUrl': 'https://www.youtube.com/watch?v=dQw4w9WgXcQ'}),
      isFalse,
    );
    expect(CourseVideoPosterBackfill.precisa({'title': 'Sem vídeo'}), isFalse);
  });
}
