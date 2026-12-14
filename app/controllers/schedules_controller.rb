class SchedulesController < ApplicationController
  include Authenticatable

  before_action :set_schedules, only: :index
  before_action :set_schedule, only: %i[edit update]

  def index
    schedules = Schedule.fetch_google_calendar_events(current_user)
    upcoming_schedules = schedules.select { |schedule| schedule[:start] >= Time.current }
    Schedule.update_lesson_events(upcoming_schedules, current_user)
  end

  def edit;end

  def update
    @schedule.assign_attributes(schedule_params)

    unless @schedule.start_at_changed?
      redirect_to schedules_path, alert: '日時に変更がありません'
      return
    end

    first_start_at = @schedule.start_at_was

    # 一覧を開くたびにGoogleカレンダーの内容でDBを上書きするため、Googleを先に更新し、失敗したらDBは変えない
    @schedule.update_google_event(current_user)

    if @schedule.save
      @schedule.notification_message(first_start_at)

      redirect_to schedules_path, notice: 'カレンダーの日時を変更し、LINEの投稿予約も完了しました'
    else
      flash[:alert] = '変更できませんでした'
      render :index,  status: :unprocessable_entity
    end
  rescue Google::Apis::AuthorizationError, Signet::AuthorizationError => e
    log_google_error(e)
    # 一覧もGoogleから取得するため、ログインし直してもらう
    log_out
    redirect_to root_path, alert: 'Googleとの連携が切れました。ログインし直してから、もう一度変更してください（LINEは送信されていません）'
  rescue Google::Apis::ServerError, Google::Apis::TransmissionError, Google::Apis::RateLimitError, Google::Apis::RequestTimeOutError => e
    log_google_error(e)
    redirect_to schedules_path, alert: 'Googleカレンダーに接続できませんでした。少し時間をおいて、もう一度お試しください（LINEは送信されていません）'
  rescue Google::Apis::Error => e
    log_google_error(e)
    redirect_to schedules_path, alert: 'この予定はアプリから変更できませんでした。Googleカレンダーで直接変更し、生徒さんには別途ご連絡ください（LINEは送信されていません）'
  end

  private

  def log_google_error(error)
    Rails.logger.warn(
      "[GoogleCalendar] schedule_id=#{@schedule.id} #{error.class}: #{error.message} " \
      "status=#{error.try(:status_code)} body=#{error.try(:body).to_s.truncate(1000)}"
    )
  end

  def schedule_params
    params.expect(schedule: [ :start_at ])
  end

  def set_schedules
    @schedules = Schedule.where(student: current_user.students).display_lessons
  end

  def set_schedule
    @schedule = Schedule.find(params[:id])
  end
end
