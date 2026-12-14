require 'test_helper'

class SchedulesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = admins(:alice)
    @student = students(:student_bob)
    @schedule = schedules(:bob_first_schedule)

    ApplicationController.any_instance.stubs(:current_user).returns(@admin)

    @yesterday_lesson = Schedule.create!(
      student: @student,
      summary: '昨日のレッスン',
      google_event_id: 'yesterday_lesson',
      start_at: Time.current - 1.day
    )

    @tomorrow_lesson = Schedule.create!(
      student: @student,
      summary: '明日のレッスン',
      google_event_id: 'tomorrow_lesson',
      start_at: Time.current + 1.day
    )

    Schedule.any_instance.stubs(:update_google_event)
    Schedule.any_instance.stubs(:notification_message)
    Schedule.stubs(:fetch_google_calendar_events).returns([])
  end

  test 'should get edit' do
    get edit_schedule_path(@schedule)

    assert_response :success
  end

  test 'should update schedule' do
    new_date = @schedule.start_at + 3.days
    patch schedule_path(@schedule), params: {
      schedule: { start_at: new_date }
     }

    assert_redirected_to schedules_path
  end

  test 'should not change schedule when google calendar rejects update' do
    original_start_at = @schedule.start_at
    Schedule.any_instance.stubs(:update_google_event).raises(Google::Apis::ClientError.new('badRequest: Bad Request', status_code: 400))
    Schedule.any_instance.expects(:notification_message).never

    patch schedule_path(@schedule), params: { schedule: { start_at: original_start_at + 3.days } }

    assert_redirected_to schedules_path
    assert_equal 'この予定はアプリから変更できませんでした。Googleカレンダーで直接変更し、生徒さんには別途ご連絡ください（LINEは送信されていません）', flash[:alert]
    assert_equal original_start_at, @schedule.reload.start_at
  end

  test 'should ask to retry when google calendar is unavailable' do
    original_start_at = @schedule.start_at
    Schedule.any_instance.stubs(:update_google_event).raises(Google::Apis::ServerError.new('backendError', status_code: 503))
    Schedule.any_instance.expects(:notification_message).never

    patch schedule_path(@schedule), params: { schedule: { start_at: original_start_at + 3.days } }

    assert_redirected_to schedules_path
    assert_equal 'Googleカレンダーに接続できませんでした。少し時間をおいて、もう一度お試しください（LINEは送信されていません）', flash[:alert]
    assert_equal original_start_at, @schedule.reload.start_at
  end

  test 'should ask to log in again when google authorization fails' do
    original_start_at = @schedule.start_at
    Schedule.any_instance.stubs(:update_google_event).raises(Signet::AuthorizationError.new('invalid_grant'))
    Schedule.any_instance.expects(:notification_message).never

    patch schedule_path(@schedule), params: { schedule: { start_at: original_start_at + 3.days } }

    assert_redirected_to root_path
    assert_equal 'Googleとの連携が切れました。ログインし直してから、もう一度変更してください（LINEは送信されていません）', flash[:alert]
    assert_equal original_start_at, @schedule.reload.start_at
  end

  test 'should get index' do
    get schedules_path

    assert_response :success
  end

  test 'should display upcoming lessons and last ended lesson' do
    second_last_ended_lesson = Schedule.create!(
      student: @student,
      summary: '2回前のレッスン',
      google_event_id: 'second_last_ended_lesson',
      start_at: @yesterday_lesson.start_at - 1.second
    )

    get schedules_path

    display_schedules = @student.schedules.display_lessons

    assert_includes display_schedules, @tomorrow_lesson
    assert_includes display_schedules, @yesterday_lesson
    refute_includes display_schedules, second_last_ended_lesson
  end
end
